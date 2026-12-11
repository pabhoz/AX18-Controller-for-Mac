// A profile is what the app edits and what gets written to the keyboard:
// three layers, each with up to six bindings and an optional LED setting.
//
// JSON shape:
// {
//   "layers": [
//     { "led": { "mode": 2, "color": "blue" },
//       "keys": { "key1": "cmd+c", "key2": ["cmd+space", "t", "enter"], "knob_right": "media:volup" } },
//     { ... }, { ... }
//   ]
// }

import Foundation

public struct LayerConfig: Equatable, Sendable {
    public var bindings: [PhysicalKey: Action]
    public var led: LEDSetting?

    public init(bindings: [PhysicalKey: Action] = [:], led: LEDSetting? = nil) {
        self.bindings = bindings
        self.led = led
    }
}

public struct Profile: Equatable, Sendable {
    public var layers: [LayerConfig]  // index 0 = layer 1

    public init(layers: [LayerConfig] = Array(repeating: LayerConfig(), count: 3)) {
        var l = layers
        while l.count < 3 { l.append(LayerConfig()) }
        self.layers = Array(l.prefix(3))
    }

    public subscript(layer: UInt8) -> LayerConfig {
        get { layers[Int(layer) - 1] }
        set { layers[Int(layer) - 1] = newValue }
    }

    // A missing binding or LED means "leave the keyboard as it is": the device has no
    // decoded "clear slot" command, so only assigned slots are ever sent.

    /// Assigned slots (and LED settings) whose value the keyboard does not have yet,
    /// according to `written` (what this tool last wrote; nil = unknown, so everything counts).
    public func pendingSlots(since written: Profile?) -> [(layer: UInt8, key: PhysicalKey?)] {
        var out: [(UInt8, PhysicalKey?)] = []
        for layer in AX18.layers {
            let mine = self[layer]
            let theirs = written?[layer]
            if let led = mine.led, led != theirs?.led { out.append((layer, nil)) }
            for k in PhysicalKey.allCases {
                if let a = mine.bindings[k], a != theirs?.bindings[k] { out.append((layer, k)) }
            }
        }
        return out
    }

    public func changeCount(since written: Profile?) -> Int { pendingSlots(since: written).count }

    /// Layers with at least one pending slot: the ones a write needs to send.
    public func layersToWrite(since written: Profile?) -> [UInt8] {
        Array(Set(pendingSlots(since: written).map(\.layer))).sorted()
    }

    /// What the keyboard holds after `sent` was written for `layers`: assigned slots are
    /// replaced, unassigned ones keep whatever was known before.
    public func recordingWrite(of sent: Profile, layers: [UInt8]) -> Profile {
        var p = self
        for layer in layers {
            for (k, a) in sent[layer].bindings { p[layer].bindings[k] = a }
            if let led = sent[layer].led { p[layer].led = led }
        }
        return p
    }

    /// Layers that have something to write.
    public var nonEmptyLayers: [UInt8] {
        AX18.layers.filter { !self[$0].bindings.isEmpty || self[$0].led != nil }
    }

    /// First-run profile. It leaves the LED alone (nil = "no cambiar"): LED mode meanings are
    /// firmware-specific and a default mode turned off the per-key lights on a real AX18.
    public static let starter: Profile = {
        func a(_ s: String) -> Action { try! ActionSyntax.parse(s) }
        var p = Profile()
        p[1] = LayerConfig(bindings: [
            .key1: a("cmd+c"), .key2: a("cmd+v"), .key3: a("media:playpause"),
            .knobLeft: a("media:voldown"), .knobPress: a("media:mute"), .knobRight: a("media:volup"),
        ])
        return p
    }()
}

// MARK: - JSON

enum ActionJSON: Codable {
    case one(String)
    case many([String])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) {
            self = .one(s)
        } else if let a = try? c.decode([String].self) {
            self = .many(a)
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "una acción debe ser un texto (\"cmd+c\") o una lista de textos (macro)")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .one(let s): try c.encode(s)
        case .many(let a): try c.encode(a)
        }
    }
}

struct LEDJSON: Codable {
    var mode: UInt8
    var color: String
}

private struct LayerJSON: Codable {
    var led: LEDJSON?
    var keys: [String: ActionJSON]?
}

private struct ProfileJSON: Codable {
    var layers: [LayerJSON]
}

public enum ProfileError: Error, CustomStringConvertible {
    case unknownControl(String)
    case unknownColor(String)
    case action(control: String, layer: Int, underlying: Error)
    case profileAction(control: String, profile: String, underlying: Error)

    public var description: String {
        switch self {
        case .unknownControl(let c): return "control desconocido: \"\(c)\" (usa key1, key2, key3, knob_left, knob_press, knob_right)"
        case .unknownColor(let c): return "color LED desconocido: \"\(c)\""
        case .action(let c, let l, let e): return "capa \(l), \(c): \(e)"
        case .profileAction(let c, let p, let e): return "perfil «\(p)», \(c): \(e)"
        }
    }
}

// Shared by the layer profile and the software profile library.

func encodeBindings(_ bindings: [PhysicalKey: Action]) -> [String: ActionJSON] {
    var keys: [String: ActionJSON] = [:]
    for (k, a) in bindings {
        let f = ActionSyntax.format(a)
        if case .keys(let s) = a, s.count > 1 { keys[k.configName] = .many(f) } else { keys[k.configName] = .one(f[0]) }
    }
    return keys
}

func decodeBindings(_ keys: [String: ActionJSON]?, wrap: (String, Error) -> Error) throws -> [PhysicalKey: Action] {
    var out: [PhysicalKey: Action] = [:]
    for (name, value) in keys ?? [:] {
        guard let key = PhysicalKey(configName: name) else { throw ProfileError.unknownControl(name) }
        do {
            switch value {
            case .one(let s): out[key] = try ActionSyntax.parse(s)
            case .many(let seq): out[key] = try ActionSyntax.parse(sequence: seq)
            }
        } catch {
            throw wrap(name, error)
        }
    }
    return out
}

func decodeLED(_ led: LEDJSON?) throws -> LEDSetting? {
    guard let led else { return nil }
    guard let color = LEDColor(syntaxName: led.color) else { throw ProfileError.unknownColor(led.color) }
    guard LEDSetting.modes.contains(led.mode) else { throw ProtocolError.invalidLEDMode(led.mode) }
    return LEDSetting(mode: led.mode, color: color)
}

func encodeLED(_ led: LEDSetting?) -> LEDJSON? {
    led.map { LEDJSON(mode: $0.mode, color: $0.color.syntaxName) }
}

public extension Profile {
    init(json data: Data) throws {
        let doc = try JSONDecoder().decode(ProfileJSON.self, from: data)
        var p = Profile()
        for (i, layer) in doc.layers.prefix(3).enumerated() {
            var cfg = LayerConfig()
            cfg.led = try decodeLED(layer.led)
            cfg.bindings = try decodeBindings(layer.keys) { ProfileError.action(control: $0, layer: i + 1, underlying: $1) }
            p.layers[i] = cfg
        }
        self = p
    }

    /// True when saving and reloading gives back exactly this profile (guards persistence).
    var roundTrips: Bool {
        guard let data = try? jsonData(), let back = try? Profile(json: data) else { return false }
        return back == self
    }

    func jsonData() throws -> Data {
        let doc = ProfileJSON(layers: layers.map { LayerJSON(led: encodeLED($0.led), keys: encodeBindings($0.bindings)) })
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(doc)
    }
}

// MARK: - Write plan

/// Reports to send for one layer, in the vendor app's order:
/// LED record (slot 0) first, then bindings by ascending key id, then the save command.
public struct LayerWrite: Equatable, Sendable {
    public let layer: UInt8
    public let reports: [[UInt8]]
    public let labels: [String]
}

public enum WritePlan {
    public static func make(_ profile: Profile, layers: [UInt8]? = nil) throws -> [LayerWrite] {
        try (layers ?? profile.nonEmptyLayers).map { layer in
            let cfg = profile[layer]
            var reports: [[UInt8]] = []
            var labels: [String] = []
            if let led = cfg.led {
                reports.append(try Report.led(led, layer: layer))
                labels.append("LED")
            }
            for key in PhysicalKey.allCases.sorted(by: { $0.rawValue < $1.rawValue }) {
                guard let action = cfg.bindings[key] else { continue }
                reports.append(try Report.binding(key, layer: layer, action: action))
                labels.append(key.configName)
            }
            reports.append(Report.save())
            labels.append("guardar capa \(layer)")
            return LayerWrite(layer: layer, reports: reports, labels: labels)
        }
    }
}
