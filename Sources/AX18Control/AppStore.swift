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

    private var watcher: DeviceWatcher?
    private var keyMonitor: Any?
    /// Screenshot mode (`-AX18Screenshot media|keys|led|log`): demo profile, nothing saved to disk.
    private let screenshotMode = UserDefaults.standard.string(forKey: "AX18Screenshot")
    /// All device I/O runs here, one operation at a time, off the Swift concurrency pool.
    private let deviceQueue = DispatchQueue(label: "ax18.device", qos: .userInitiated)
    /// Bumped on every plug/unplug so late query results from an old connection are dropped.
    private var connectionGeneration = 0

    init() {
        var startupError: String?
        switch Self.load("profile.json") {
        case .missing: profile = .starter
        case .loaded(let p): profile = p
        case .broken(let backup):
            profile = Profile()
            startupError = "no pude leer tu perfil guardado; lo moví a \(backup) y empecé uno vacío"
        }
        if case .loaded(let w) = Self.load("written.json") { written = w } else { written = nil }
        lastError = startupError
        if let startupError { log.append(LogLine(kind: .error, text: "✕ " + startupError)) }
        if let mode = screenshotMode {
            prepareScreenshot(mode)
        }
        watcher = DeviceWatcher { [weak self] present in
            Task { @MainActor in self?.deviceChanged(present) }
        }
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
        written = nil
        lastError = nil
        log = []
        dryRun = true
        switch mode {
        case "keys": select(.control(.key3))
        case "led": selectLayer(2); select(.led)
        case "log":
            select(.control(.key1))
            write()
        default: select(.control(.knobRight))
        }
        if mode != "log" { dryRun = false }
    }

    // MARK: - Derived

    var layerConfig: LayerConfig { profile[layer] }
    var changeCount: Int { profile.changeCount(since: written) }
    var canWrite: Bool { busy == nil && (dryRun || (connected && layout?.isSupported == true)) }

    func action(_ key: PhysicalKey) -> Action? { profile[layer].bindings[key] }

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
        profile[layer].bindings[key] = action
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
        let current = profile[layer].led ?? LEDSetting(mode: 1, color: .cyan)
        profile[layer].led = LEDSetting(mode: mode ?? current.mode, color: color ?? current.color)
    }

    func clearLED() { profile[layer].led = nil }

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
        let snapshot = profile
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

    func exportProfile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "ax18-perfil.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try profile.jsonData().write(to: url) } catch { fail("no pude exportar: \(error)") }
    }

    func importProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { profile = try Profile(json: Data(contentsOf: url)) } catch { fail("no pude importar: \(error)") }
    }

    // MARK: - Persistence (~/Library/Application Support/AX18 Control)

    private enum Loaded {
        case missing
        case loaded(Profile)
        case broken(backup: String)
    }

    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("AX18 Control", isDirectory: true)
    }

    private static func load(_ name: String) -> Loaded {
        let url = folder.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return .missing }
        if let p = try? Profile(json: data) { return .loaded(p) }
        // Never silently replace a file we cannot read: keep it aside for the user.
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backup = url.deletingPathExtension().lastPathComponent + ".ilegible-\(stamp).json"
        try? FileManager.default.moveItem(at: url, to: folder.appendingPathComponent(backup))
        return .broken(backup: backup)
    }

    private func save(_ profile: Profile?, as name: String) {
        guard screenshotMode == nil else { return }
        let url = Self.folder.appendingPathComponent(name)
        guard let profile else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        guard profile.roundTrips, let data = try? profile.jsonData() else {
            fail("no guardé \(name): el perfil no se puede volver a leer igual")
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
}
