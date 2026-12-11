import AppKit
import AX18Core
import AX18HID
import SwiftUI
import UniformTypeIdentifiers

enum Selection: Equatable {
    case control(PhysicalKey)
    case led
}

enum CaptureMode {
    case replace  // the captured combo becomes the whole action
    case append   // the captured combo is added as a macro step
}

struct LogLine: Identifiable {
    enum Kind { case tx, ok, save, error, info }
    let id = UUID()
    let kind: Kind
    let text: String
}

@MainActor
final class AppStore: ObservableObject {
    @Published var profile: Profile { didSet { persist() } }
    /// What this app last wrote to the keyboard, slot by slot (nil = unknown).
    @Published private(set) var written: Profile? { didSet { persistWritten() } }
    @Published var layer: UInt8 = 1
    @Published var selection: Selection = .control(.knobRight)
    @Published var editorTab: EditorTab = .media
    @Published private(set) var connected = false
    @Published private(set) var layout: DeviceLayout?
    @Published private(set) var productID: Int?
    @Published private(set) var busy: String?
    @Published var dryRun = false
    @Published var showLog = false
    @Published private(set) var log: [LogLine] = []
    @Published private(set) var capturing: CaptureMode?
    @Published private(set) var captureHint: String?
    @Published private(set) var lastError: String?
    /// Software profiles; `library.enabled` = "modo perfiles".
    @Published var library: ProfileLibrary {
        didSet {
            persistLibrary()
            if oldValue.enabled != library.enabled { applyEngine(prompt: true) }
        }
    }
    /// Typed combo for shortcuts macOS keeps for itself (⌘⇧3/4/5…), e.g. "cmd+shift+4".
    @Published var comboText = ""
    @Published private(set) var comboError: String?
    @Published private(set) var accessibilityOK = true

    private var watcher: DeviceWatcher?
    private var keyMonitor: Any?
    /// Screenshot mode (`-AX18Screenshot media|keys|led|log|perfiles`): demo profile, nothing saved to disk.
    private let screenshotMode = UserDefaults.standard.string(forKey: "AX18Screenshot")
    /// All device I/O runs here, one operation at a time, off the Swift concurrency pool.
    private let deviceQueue = DispatchQueue(label: "ax18.device", qos: .userInitiated)
    /// Bumped on every plug/unplug so late query results from an old connection are dropped.
    private var connectionGeneration = 0
    private let hotKeys = HotKeys()
    private var knob = HoldGesture()
    private var holdTimer: DispatchWorkItem?
    private let hud = ProfileHUD()
    private var activeObserver: Any?
    /// False until perfiles.json exists: the first switch to PERFILES migrates the layers as
    /// they are at that moment, not as they were at launch.
    private var libraryExists = false

    init() {
        var startupErrors: [String] = []
        let loadedProfile: Profile
        switch Self.load("profile.json", Profile.init(json:)) {
        case .missing: loadedProfile = .starter
        case .loaded(let p): loadedProfile = p
        case .broken(let backup):
            loadedProfile = Profile()
            startupErrors.append("no pude leer tu perfil guardado; lo moví a \(backup) y empecé uno vacío")
        }
        profile = loadedProfile
        if case .loaded(let w) = Self.load("written.json", Profile.init(json:)) { written = w } else { written = nil }
        switch Self.load("perfiles.json", ProfileLibrary.init(json:)) {
        case .loaded(let l):
            library = l
            libraryExists = true
        case .missing: library = ProfileLibrary(from: loadedProfile)
        case .broken(let backup):
            library = ProfileLibrary(from: loadedProfile)
            startupErrors.append("no pude leer tus perfiles; los moví a \(backup)")
        }
        lastError = startupErrors.isEmpty ? nil : startupErrors.joined(separator: " · ")
        for e in startupErrors { log.append(LogLine(kind: .error, text: "✕ " + e)) }
        if let mode = screenshotMode {
            prepareScreenshot(mode)
        }
        watcher = DeviceWatcher { [weak self] present in
            Task { @MainActor in self?.deviceChanged(present) }
        }
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.recheckAccessibility() }
        }
        applyEngine(prompt: false)
    }

    /// Puts the window in a documented state for README screenshots. Uses a demo profile and
    /// dry-run only, and disables persistence, so the user's saved profile is never touched.
    private func prepareScreenshot(_ mode: String) {
        func a(_ s: String) -> Action { try! ActionSyntax.parse(s) }
        var demo = Profile.starter
        demo[1].bindings[.key3] = try! ActionSyntax.parse(sequence: ["cmd+space", "t", "e", "r", "m", "enter"])
        demo[2] = LayerConfig(bindings: [
            .key1: a("cmd+z"), .key2: a("cmd+shift+z"), .key3: a("cmd+shift+4"),
            .knobLeft: a("cmd+-"), .knobPress: a("cmd+0"), .knobRight: a("cmd+="),
        ], led: LEDSetting(mode: 1, color: .purple))
        profile = demo
        library = ProfileLibrary(from: demo)
        written = nil
        lastError = nil
        log = []
        dryRun = true
        switch mode {
        case "keys": select(.control(.key3))
        case "led": selectLayer(2); select(.led)
        case "perfiles":
            var lib = ProfileLibrary(profiles: [
                SoftProfile(name: "Música", bindings: demo[1].bindings),
                SoftProfile(name: "Edición", bindings: demo[2].bindings),
                SoftProfile(name: "Zoom", bindings: [.key1: a("cmd+shift+4"), .knobPress: a("cmd+shift+5")]),
            ], enabled: true, led: LEDSetting(mode: 4, color: .cyan))
            lib.select(1)
            library = lib
            select(.control(.key3))
        case "log":
            select(.control(.key1))
            write()
        default: select(.control(.knobRight))
        }
        if mode != "log" { dryRun = false }
    }

    // MARK: - Derived

    var softMode: Bool { library.enabled }

    /// What the editor shows: the selected layer, or the active profile in software mode.
    var layerConfig: LayerConfig {
        softMode ? LayerConfig(bindings: library.current.bindings, led: library.led) : profile[layer]
    }

    /// "capa 2" or the active profile's name, for panel headers.
    var editingTitle: String { softMode ? library.currentName : "capa \(layer)" }

    /// What the keyboard should hold in the current mode.
    private var target: Profile { softMode ? Bridge.profile(led: library.led) : profile }

    var changeCount: Int { target.changeCount(since: written) }

    /// Layer mode after using profiles: controls that still send a bridge key because the
    /// layer profile leaves them unassigned.
    var bridgeLeftovers: Int { softMode ? 0 : Bridge.leftovers(in: profile, written: written).count }
    var canWrite: Bool { busy == nil && (dryRun || (connected && layout?.isSupported == true)) }

    func action(_ key: PhysicalKey) -> Action? { layerConfig.bindings[key] }

    var selectedKey: PhysicalKey? {
        if case .control(let k) = selection { return k }
        return nil
    }

    // MARK: - Editing

    func select(_ s: Selection) {
        stopCapture()
        selection = s
        syncTab()
    }

    func selectLayer(_ l: UInt8) {
        stopCapture()
        layer = l
        syncTab()
    }

    /// Opens the editor on the tab that matches the selected control's current action.
    private func syncTab() {
        if case .control(let k) = selection { editorTab = .of(action(k)) }
    }

    func set(_ action: Action?, for key: PhysicalKey) {
        if softMode { library.current.bindings[key] = action } else { profile[layer].bindings[key] = action }
    }

    func steps(_ key: PhysicalKey) -> [KeyStroke] {
        if case .keys(let s) = action(key) { return s }
        return []
    }

    /// Sets keyboard steps, dropping steps left with neither key nor modifiers.
    private func setSteps(_ steps: [KeyStroke], for key: PhysicalKey) {
        let clean = steps.filter { !$0.isEmpty }
        set(clean.isEmpty ? nil : .keys(clean), for: key)
    }

    func toggleModifier(_ m: Modifiers, on key: PhysicalKey) {
        var s = steps(key)
        if s.isEmpty { s = [KeyStroke(key: 0)] }
        var last = s.removeLast()
        if last.modifiers.contains(m) { last.modifiers.remove(m) } else { last.modifiers.insert(m) }
        setSteps(s + [last], for: key)
    }

    func removeStep(_ index: Int, on key: PhysicalKey) {
        var s = steps(key)
        guard s.indices.contains(index) else { return }
        s.remove(at: index)
        setSteps(s, for: key)
    }

    func setLED(mode: UInt8? = nil, color: LEDColor? = nil) {
        let current = layerConfig.led ?? LEDSetting(mode: 1, color: .cyan)
        let led = LEDSetting(mode: mode ?? current.mode, color: color ?? current.color)
        if softMode { library.led = led } else { profile[layer].led = led }
    }

    func clearLED() {
        if softMode { library.led = nil } else { profile[layer].led = nil }
    }

    /// Applies the typed combo: "cmd+shift+4", a macro "cmd+space, t, enter", "media:mute"…
    func applyComboText(append: Bool) {
        guard case .control(let key) = selection else { return }
        let text = comboText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        do {
            let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            let action = parts.count > 1 ? try ActionSyntax.parse(sequence: parts) : try ActionSyntax.parse(text)
            if softMode, Bridge.containsTrigger(action) {
                comboError = "F13 y F16–F20 sin modificadores los usa el modo perfiles; agrega un modificador"
                return
            }
            if append, case .keys(let new) = action {
                let s = steps(key)
                guard s.count + new.count <= AX18.maxKeyStrokes else {
                    comboError = "una macro admite hasta \(AX18.maxKeyStrokes) pasos"
                    return
                }
                setSteps(s + new, for: key)
            } else {
                set(action, for: key)
                editorTab = .of(action)
            }
            comboText = ""
            comboError = nil
        } catch {
            comboError = "\(error)"
        }
    }

    // MARK: - Software profiles

    func setSoftMode(_ on: Bool) {
        stopCapture()
        if on && !libraryExists {
            library = ProfileLibrary(from: profile)
            libraryExists = true
        }
        library.enabled = on
        syncTab()
    }

    func selectProfile(_ index: Int, announce: Bool = false) {
        stopCapture()
        library.select(index)
        syncTab()
        if announce { announceProfile() }
    }

    func addProfile(copying: Bool) {
        stopCapture()
        if !library.add(copyingCurrent: copying) { fail("máximo \(ProfileLibrary.maxProfiles) perfiles") }
        syncTab()
    }

    func removeProfile() {
        stopCapture()
        library.removeCurrent()
        syncTab()
    }

    var profileName: String {
        get { library.current.name }
        set { library.rename(newValue) }
    }

    func recheckAccessibility() {
        guard softMode else { return }
        accessibilityOK = Performer.isTrusted(prompt: false)
    }

    func requestAccessibility() {
        accessibilityOK = Performer.isTrusted(prompt: false)
        if !accessibilityOK { Performer.openAccessibilitySettings() }
    }

    /// Starts or stops listening for the bridge keys.
    private func applyEngine(prompt: Bool) {
        let on = library.enabled && screenshotMode == nil
        AppDelegate.keepRunning = on
        guard on else {
            hotKeys.unregister()
            holdTimer?.cancel()
            knob = HoldGesture()
            return
        }
        hotKeys.onEvent = { [weak self] key, pressed, time in
            self?.hotKey(key, pressed: pressed, at: time)
        }
        let failed = hotKeys.register()
        if !failed.isEmpty {
            let names = Bridge.triggers.filter { failed.contains($0.key) }.map(\.label).joined(separator: ", ")
            fail("otra app ya usa \(names): esos controles no funcionarán en modo perfiles")
        }
        // The system dialog only when the user turns the mode on, not on every launch.
        accessibilityOK = Performer.isTrusted(prompt: prompt)
    }

    private func hotKey(_ key: PhysicalKey, pressed: Bool, at time: TimeInterval) {
        guard softMode else { return }
        guard key == .knobPress else {
            if pressed { perform(key) }
            return
        }
        if pressed {
            guard knob.down(at: time) else { return }  // auto-repeat while held
            holdTimer?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if self.knob.timerFired(at: ProcessInfo.processInfo.systemUptime) == .hold { self.nextProfile() }
            }
            holdTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + knob.threshold, execute: work)
        } else {
            holdTimer?.cancel()
            switch knob.up(at: time) {
            case .tap: perform(.knobPress)
            case .hold: nextProfile()
            case .none: break
            }
        }
    }

    private func perform(_ key: PhysicalKey) {
        guard let action = library.current.bindings[key] else { return }
        guard !Performer.needsAccessibility(action) || Performer.isTrusted(prompt: false) else {
            accessibilityOK = false
            hud.show(title: "Falta un permiso", subtitle: "Accesibilidad · AX18 Controller", warning: true)
            return
        }
        if Performer.needsAccessibility(action) { accessibilityOK = true }
        if let problem = Performer.perform(action) { fail("\(Geo.longName(key)): \(problem)") }
    }

    func nextProfile() {
        stopCapture()
        library.next()
        syncTab()
        announceProfile()
    }

    private func announceProfile() {
        hud.show(title: library.currentName, subtitle: "Perfil \(library.active + 1) de \(library.count)")
    }

    // MARK: - Key capture

    func startCapture(_ mode: CaptureMode) {
        guard case .control(let key) = selection else { return }
        stopCapture()
        capturing = mode
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            // Esc cancels. To bind Escape itself, import it from a profile ("esc").
            if event.keyCode == 53 {
                self.stopCapture()
                return nil
            }
            guard let usage = MacKeyCode.toUsage[event.keyCode] else {
                self.captureHint = "esa tecla no se puede asignar; prueba otra"
                return nil
            }
            var mods: Modifiers = []
            let f = event.modifierFlags
            if f.contains(.control) { mods.insert(.ctrl) }
            if f.contains(.option) { mods.insert(.alt) }
            if f.contains(.shift) { mods.insert(.shift) }
            if f.contains(.command) { mods.insert(.cmd) }
            let stroke = KeyStroke(modifiers: mods, key: usage)
            switch mode {
            case .replace:
                self.setSteps([stroke], for: key)
            case .append:
                let s = self.steps(key)
                if s.count < AX18.maxKeyStrokes { self.setSteps(s + [stroke], for: key) }
            }
            self.stopCapture()
            return nil
        }
    }

    func stopCapture() {
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
        capturing = nil
        captureHint = nil
    }

    // MARK: - Device

    private func deviceChanged(_ present: Bool) {
        connectionGeneration += 1
        connected = present
        layout = nil
        productID = nil
        guard present else { return }
        let generation = connectionGeneration
        append(.tx, "→ \(Hex.string(Report.query()))  consulta")
        deviceQueue.async {
            let dev = AX18Device.find()
            let reply = try? dev?.query()
            let pid = dev?.productID
            Task { @MainActor in
                guard generation == self.connectionGeneration else { return }  // stale
                self.productID = pid
                guard let reply, let layout = DeviceLayout(reply: reply) else {
                    self.append(.error, "✕ el teclado no respondió a la consulta")
                    return
                }
                self.layout = layout
                self.append(.info, "← \(Hex.string(reply))  \(layout.keys) teclas · \(layout.knobs) perilla")
                if !layout.isSupported {
                    self.fail(HIDError.unsupportedLayout(layout).description)
                }
            }
        }
    }

    func write() {
        guard busy == nil else { return }
        stopCapture()
        lastError = nil
        let snapshot = target
        let layers = snapshot.layersToWrite(since: written)
        guard !layers.isEmpty else {
            append(.info, "nada pendiente: el teclado ya tiene todo lo asignado")
            return
        }
        let plan: [LayerWrite]
        do { plan = try WritePlan.make(snapshot, layers: layers) } catch {
            fail("\(error)")
            return
        }
        if dryRun {
            for step in plan {
                for (r, label) in zip(step.reports, step.labels) { logSent(r, label) }
            }
            append(.info, "modo prueba: no se envió nada")
            showLog = true
            return
        }
        guard connected else {
            fail(HIDError.notFound.description)
            return
        }
        busy = "VERIFICANDO…"
        deviceQueue.async {
            let result: Result<Void, Error>
            if let dev = AX18Device.find() {
                result = Result {
                    try dev.write(plan, progress: { layer, i, n in
                        Task { @MainActor in self.busy = "CAPA \(layer) · \(i)/\(n)" }
                    }, sent: { report, label in
                        Task { @MainActor in self.logSent(report, label) }
                    })
                }
            } else {
                result = .failure(HIDError.notFound)
            }
            Task { @MainActor in
                self.busy = nil
                switch result {
                case .success:
                    self.written = (self.written ?? Profile()).recordingWrite(of: snapshot, layers: layers)
                    self.append(.ok, "✓ escrito en el teclado")
                case .failure(let error):
                    self.fail("\(error)")
                }
            }
        }
    }

    private func logSent(_ report: [UInt8], _ label: String) {
        let isSave = report[1] == 0xFD && report[2] == 0xFE
        append(isSave ? .save : .tx, "→ \(Hex.string(report))  \(label)")
    }

    private func fail(_ message: String) {
        lastError = message
        append(.error, "✕ \(message)")
    }

    private func append(_ kind: LogLine.Kind, _ text: String) {
        log.append(LogLine(kind: kind, text: text))
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }

    // MARK: - Import / export

    /// Exports the layer profile, or the profile library in software mode.
    func exportProfile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = softMode ? "ax18-perfiles.json" : "ax18-perfil.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try (softMode ? library.jsonData() : profile.jsonData()).write(to: url)
        } catch { fail("no pude exportar: \(error)") }
    }

    /// Imports either format: a library (has "profiles") or a layer profile (has "layers").
    func importProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            if ProfileLibrary.looksLikeLibrary(data) {
                var imported = try ProfileLibrary(json: data)
                imported.enabled = library.enabled  // importing never switches mode by itself
                let listed = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["profiles"] as? [Any]
                library = imported
                libraryExists = true
                var note = "importados \(imported.count) perfiles"
                if let n = listed?.count, n > imported.count { note += " (solo caben \(ProfileLibrary.maxProfiles); se omitieron \(n - imported.count))" }
                if !softMode { note += "; se usan en el modo PERFILES" }
                append(.info, note)
            } else {
                profile = try Profile(json: data)
                append(.info, softMode ? "importado un perfil de capas; se usa en el modo CAPAS" : "importado el perfil de capas")
            }
            syncTab()
        } catch { fail("no pude importar: \(error)") }
    }

    // MARK: - Persistence (~/Library/Application Support/AX18 Control)

    private enum Loaded<T> {
        case missing
        case loaded(T)
        case broken(backup: String)
    }

    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("AX18 Control", isDirectory: true)
    }

    private static func load<T>(_ name: String, _ decode: (Data) throws -> T) -> Loaded<T> {
        let url = folder.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return .missing }
        if let p = try? decode(data) { return .loaded(p) }
        // Screenshot mode never touches the user's files.
        if UserDefaults.standard.string(forKey: "AX18Screenshot") != nil { return .missing }
        // Never silently replace a file we cannot read: keep it aside for the user.
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backup = url.deletingPathExtension().lastPathComponent + ".ilegible-\(stamp).json"
        try? FileManager.default.moveItem(at: url, to: folder.appendingPathComponent(backup))
        return .broken(backup: backup)
    }

    private func save(_ profile: Profile?, as name: String) {
        guard let profile else {
            guard screenshotMode == nil else { return }
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(name))
            return
        }
        writeFile(profile.roundTrips ? try? profile.jsonData() : nil, as: name)
    }

    /// Writes atomically; nil data means "would not read back the same": refuse to save.
    private func writeFile(_ data: Data?, as name: String) {
        guard screenshotMode == nil else { return }
        let url = Self.folder.appendingPathComponent(name)
        guard let data else {
            fail("no guardé \(name): no se puede volver a leer igual")
            return
        }
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            fail("no pude guardar \(name): \(error.localizedDescription)")
        }
    }

    private func persist() { save(profile, as: "profile.json") }
    private func persistWritten() { save(written, as: "written.json") }
    private func persistLibrary() { writeFile(library.roundTrips ? try? library.jsonData() : nil, as: "perfiles.json") }
}
