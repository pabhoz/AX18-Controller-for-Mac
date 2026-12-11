// Software profiles ("modo perfiles").
//
// The AX18 keeps three hardware layers but exposes no command to switch between them, and
// how (or whether) the firmware switches layers on its own is unknown. In software mode the
// keyboard is programmed once with a "bridge": every control sends a unique function key
// (F13, F16–F20). The app catches those keys globally and performs the action of the
// active profile, so profiles (up to 12) are named and switch instantly without rewriting
// the keyboard's flash. Holding the knob down switches to the next profile.
//
// JSON shape (perfiles.json):
// {
//   "enabled": true, "active": 0,
//   "led": { "mode": 4, "color": "cyan" },
//   "profiles": [ { "name": "Música", "keys": { "key1": "media:prev", ... } }, ... ]
// }

import Foundation

public struct SoftProfile: Equatable, Sendable {
    public var name: String
    public var bindings: [PhysicalKey: Action]

    public init(name: String, bindings: [PhysicalKey: Action] = [:]) {
        self.name = name
        self.bindings = bindings
    }
}

public struct ProfileLibrary: Equatable, Sendable {
    public static let maxProfiles = 12
    public static let maxNameLength = 24

    public private(set) var profiles: [SoftProfile]
    public private(set) var active: Int
    /// Software mode on: the bridge is the expected keyboard content and the app performs actions.
    public var enabled: Bool
    /// LED written together with the bridge (the same on every hardware layer).
    public var led: LEDSetting?

    public init(profiles: [SoftProfile] = [], active: Int = 0, enabled: Bool = false, led: LEDSetting? = nil) {
        var list = Array(profiles.prefix(Self.maxProfiles))
        if list.isEmpty { list = [SoftProfile(name: "Perfil 1")] }
        self.profiles = list
        self.active = min(max(active, 0), list.count - 1)
        self.enabled = enabled
        self.led = led
    }

    /// Migration for the first switch to software mode: every hardware layer with bindings
    /// becomes a profile.
    public init(from profile: Profile) {
        let used = AX18.layers.filter { !profile[$0].bindings.isEmpty }
        let list = used.map { SoftProfile(name: "Capa \($0)", bindings: profile[$0].bindings) }
        self.init(profiles: list, led: profile[1].led)
    }

    public var current: SoftProfile {
        get { profiles[active] }
        set { profiles[active] = newValue }
    }

    public var count: Int { profiles.count }

    /// Name to show: a blank name falls back to its position.
    public func displayName(_ index: Int) -> String {
        let n = profiles[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "Perfil \(index + 1)" : n
    }

    public var currentName: String { displayName(active) }

    public mutating func select(_ index: Int) {
        guard profiles.indices.contains(index) else { return }
        active = index
    }

    /// Cycles to the next profile (wraps around).
    public mutating func next() { active = (active + 1) % profiles.count }

    public mutating func rename(_ name: String) {
        current.name = String(name.prefix(Self.maxNameLength))
    }

    /// Inserts a new profile after the active one and selects it. False when full.
    @discardableResult
    public mutating func add(copyingCurrent: Bool) -> Bool {
        guard profiles.count < Self.maxProfiles else { return false }
        let base = copyingCurrent ? "\(currentName) copia" : "Perfil \(profiles.count + 1)"
        let p = SoftProfile(name: String(base.prefix(Self.maxNameLength)), bindings: copyingCurrent ? current.bindings : [:])
        profiles.insert(p, at: active + 1)
        active += 1
        return true
    }

    /// Removes the active profile. False when it is the last one.
    @discardableResult
    public mutating func removeCurrent() -> Bool {
        guard profiles.count > 1 else { return false }
        profiles.remove(at: active)
        active = min(active, profiles.count - 1)
        return true
    }
}

// MARK: - JSON

private struct SoftProfileJSON: Codable {
    var name: String
    var keys: [String: ActionJSON]?
}

private struct LibraryJSON: Codable {
    var enabled: Bool?
    var active: Int?
    var led: LEDJSON?
    var profiles: [SoftProfileJSON]
}

public extension ProfileLibrary {
    init(json data: Data) throws {
        let doc = try JSONDecoder().decode(LibraryJSON.self, from: data)
        let list = try doc.profiles.map { p in
            SoftProfile(name: p.name, bindings: try decodeBindings(p.keys) {
                ProfileError.profileAction(control: $0, profile: p.name, underlying: $1)
            })
        }
        self.init(profiles: list, active: doc.active ?? 0, enabled: doc.enabled ?? false, led: try decodeLED(doc.led))
    }

    func jsonData() throws -> Data {
        let doc = LibraryJSON(
            enabled: enabled, active: active, led: encodeLED(led),
            profiles: profiles.map { SoftProfileJSON(name: $0.name, keys: encodeBindings($0.bindings)) }
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(doc)
    }

    /// True when saving and reloading gives back exactly this library (guards persistence).
    var roundTrips: Bool {
        guard let data = try? jsonData(), let back = try? ProfileLibrary(json: data) else { return false }
        return back == self
    }

    /// True for JSON that looks like a profile library rather than a layer profile.
    static func looksLikeLibrary(_ data: Data) -> Bool {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return obj["profiles"] != nil
    }
}

// MARK: - Bridge

/// What the keyboard holds in software mode: each control sends its own function key.
/// F14/F15 are skipped (macOS uses them for display brightness); F21–F24 have no macOS key code.
public enum Bridge {
    public static let triggers: [(key: PhysicalKey, usage: UInt8, label: String)] = [
        (.key1, 0x68, "F13"), (.key2, 0x6B, "F16"), (.key3, 0x6C, "F17"),
        (.knobLeft, 0x6D, "F18"), (.knobPress, 0x6E, "F19"), (.knobRight, 0x6F, "F20"),
    ]

    /// The bridge on all three hardware layers, so it works whatever layer the keyboard is on.
    public static func profile(led: LEDSetting?) -> Profile {
        var p = Profile()
        for layer in AX18.layers {
            var cfg = LayerConfig(led: led)
            for t in triggers { cfg.bindings[t.key] = .keys([KeyStroke(key: t.usage)]) }
            p[layer] = cfg
        }
        return p
    }

    /// A bare bridge key as an action would trigger its own hot key again (an endless loop),
    /// or another control's action. Software mode refuses it.
    public static func isTrigger(_ stroke: KeyStroke) -> Bool {
        stroke.modifiers.isEmpty && triggers.contains { $0.usage == stroke.key }
    }

    public static func containsTrigger(_ action: Action) -> Bool {
        if case .keys(let steps) = action { return steps.contains(where: isTrigger) }
        return false
    }

    /// Slots where the keyboard still holds a bridge key (per `written`) that `profile`
    /// leaves unassigned: in layer mode those controls keep sending F13/F16–F20.
    public static func leftovers(in profile: Profile, written: Profile?) -> [(layer: UInt8, key: PhysicalKey)] {
        guard let written else { return [] }
        var out: [(UInt8, PhysicalKey)] = []
        for layer in AX18.layers {
            for k in PhysicalKey.allCases where profile[layer].bindings[k] == nil {
                if let a = written[layer].bindings[k], containsTrigger(a) { out.append((layer, k)) }
            }
        }
        return out
    }

    public static func key(forMacKeyCode code: UInt16) -> PhysicalKey? {
        guard let usage = MacKeyCode.toUsage[code] else { return nil }
        return triggers.first(where: { $0.usage == usage })?.key
    }

    public static func macKeyCode(for key: PhysicalKey) -> UInt16? {
        guard let usage = triggers.first(where: { $0.key == key })?.usage else { return nil }
        return MacKeyCode.fromUsage[usage]
    }
}

// MARK: - Hold gesture

/// Tells a short press from a hold. The app calls `down`/`up` with event times and
/// `timerFired` when `threshold` has elapsed since `down`; a hold is reported once,
/// as soon as it is known, and the release that follows it is swallowed.
public struct HoldGesture: Equatable, Sendable {
    public enum Event: Equatable, Sendable { case none, tap, hold }

    public var threshold: TimeInterval
    /// A press older than this with no release means the release was lost (sleep, secure
    /// input…): the next press starts over instead of being ignored as auto-repeat.
    public static let staleAfter: TimeInterval = 5
    public private(set) var isDown = false
    private var downAt: TimeInterval = 0
    private var holdReported = false

    public init(threshold: TimeInterval = 0.6) { self.threshold = threshold }

    /// Returns false for a repeated "down" while already held (auto-repeat): ignore it.
    @discardableResult
    public mutating func down(at t: TimeInterval) -> Bool {
        guard !isDown || t - downAt > Self.staleAfter else { return false }
        isDown = true
        downAt = t
        holdReported = false
        return true
    }

    public mutating func timerFired(at t: TimeInterval) -> Event {
        guard isDown, !holdReported, t - downAt >= threshold else { return .none }
        holdReported = true
        return .hold
    }

    public mutating func up(at t: TimeInterval) -> Event {
        guard isDown else { return .none }
        isDown = false
        if holdReported { return .none }
        return t - downAt >= threshold ? .hold : .tap
    }
}

// MARK: - Performing actions on the Mac

/// How the app reproduces a consumer (media) usage without the keyboard.
public enum SoftMedia: Equatable, Sendable {
    case systemKey(Int32)   // NX_KEYTYPE_* posted as a system-defined event
    case shortcut(KeyStroke)
    case openApp(String)    // bundle identifier
    case unsupported

    public static func of(_ usage: UInt16) -> SoftMedia {
        switch usage {
        case 0x00E9: return .systemKey(0)   // NX_KEYTYPE_SOUND_UP
        case 0x00EA: return .systemKey(1)   // NX_KEYTYPE_SOUND_DOWN
        case 0x006F: return .systemKey(2)   // NX_KEYTYPE_BRIGHTNESS_UP
        case 0x0070: return .systemKey(3)   // NX_KEYTYPE_BRIGHTNESS_DOWN
        case 0x00E2: return .systemKey(7)   // NX_KEYTYPE_MUTE
        case 0x00CD: return .systemKey(16)  // NX_KEYTYPE_PLAY
        case 0x00B5: return .systemKey(17)  // NX_KEYTYPE_NEXT
        case 0x00B6: return .systemKey(18)  // NX_KEYTYPE_PREVIOUS
        case 0x0192: return .openApp("com.apple.calculator")
        case 0x018A: return .openApp("com.apple.mail")
        case 0x0194: return .openApp("com.apple.finder")
        case 0x0183: return .openApp("com.apple.Music")
        case 0x0224: return .shortcut(KeyStroke(modifiers: .cmd, key: 0x2F))  // ⌘[
        case 0x0225: return .shortcut(KeyStroke(modifiers: .cmd, key: 0x30))  // ⌘]
        case 0x0227: return .shortcut(KeyStroke(modifiers: .cmd, key: 0x15))  // ⌘R
        case 0x0223: return .shortcut(KeyStroke(modifiers: [.cmd, .shift], key: 0x0B))  // ⌘⇧H
        default: return .unsupported
        }
    }
}
