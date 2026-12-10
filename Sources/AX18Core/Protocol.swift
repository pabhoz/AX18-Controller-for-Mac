// Wire protocol of the EnergyFort AX18 mini keyboard (USB 514C:8851, also 514C:8850).
//
// Reverse-engineered statically from the vendor app MINI_KEYBOARD.app (Qt, hidapi),
// functions Widget::HID_write, SetBasicKey, SetFunKey, SetMulKey, SetMousePage,
// SetRgb_Led_Key, on_changeButtonGroup, Read_KeyBoard_KeyNum. See docs/PROTOCOL.md.
//
// Every report is 65 bytes: report id 0x03 followed by a 64-byte payload.
// A binding is a 50-byte record placed right after the report id:
//
//   rec[0]  0xFD                 (0xFE for the LED record)
//   rec[1]  physical key id      (0xB0 for the LED record)
//   rec[2]  layer, 1...3
//   rec[3]  action kind          (1 keyboard, 2 media, 3 mouse, 8 LED)
//   rec[4...8] zero
//   rec[9]  entry count
//   rec[10+2i] modifier / low byte, rec[11+2i] key code / high byte
//
// After the records of a layer the vendor app sends 03 FD FE FF ("save") and waits 1 s.

import Foundation

public enum AX18 {
    public static let vendorID: Int = 0x514C
    /// Only the PID verified on real hardware. The vendor app also accepts 0x8850, whose layout is unknown.
    public static let productIDs: [Int] = [0x8851]
    /// Layout this tool's key ids are valid for (3 keys + 1 knob, "3add1").
    public static let expectedLayout = (keys: 3, knobs: 1)
    /// Highest usage in the device's consumer collection (report descriptor: Usage Maximum 0x02FF).
    public static let maxConsumerUsage: UInt16 = 0x02FF
    public static let configUsagePage: Int = 0xFF00
    public static let reportID: UInt8 = 0x03
    public static let reportLength = 65
    public static let recordLength = 50
    public static let maxKeyStrokes = (recordLength - 10) / 2  // 20
    public static let layers: [UInt8] = [1, 2, 3]
    /// Pause the vendor app makes after each layer's save command.
    public static let saveDelay: Double = 1.0
}

/// Physical controls of the 3-key + 1-knob model ("3add1" in the vendor app).
public enum PhysicalKey: UInt8, CaseIterable, Codable, Hashable, Sendable {
    case key1 = 1, key2 = 2, key3 = 3
    case knobLeft = 16, knobPress = 17, knobRight = 18

    public var configName: String {
        switch self {
        case .key1: return "key1"
        case .key2: return "key2"
        case .key3: return "key3"
        case .knobLeft: return "knob_left"
        case .knobPress: return "knob_press"
        case .knobRight: return "knob_right"
        }
    }

    public init?(configName: String) {
        guard let k = PhysicalKey.allCases.first(where: { $0.configName == configName }) else { return nil }
        self = k
    }
}

public struct KeyStroke: Equatable, Hashable, Sendable {
    public var modifiers: Modifiers
    public var key: UInt8  // HID keyboard usage; 0 = modifiers only
    public init(modifiers: Modifiers = [], key: UInt8) {
        self.modifiers = modifiers
        self.key = key
    }

    /// No key and no modifiers: never valid as a macro step.
    public var isEmpty: Bool { key == 0 && modifiers.isEmpty }
}

public enum MouseAction: Equatable, Hashable, CaseIterable, Sendable {
    case leftClick, rightClick, middleClick
    case wheelUp, wheelDown
    case ctrlWheelUp, ctrlWheelDown
    case shiftWheelUp, shiftWheelDown
    case altWheelUp, altWheelDown

    /// (modifier byte, buttons byte, wheel byte) as written by Widget::SetMousePage.
    var bytes: (mod: UInt8, buttons: UInt8, wheel: UInt8) {
        switch self {
        case .leftClick: return (0, 1, 0)
        case .rightClick: return (0, 2, 0)
        case .middleClick: return (0, 4, 0)
        case .wheelUp: return (0, 0, 0x01)
        case .wheelDown: return (0, 0, 0xFF)
        case .ctrlWheelUp: return (1, 0, 0x01)
        case .ctrlWheelDown: return (1, 0, 0xFF)
        case .shiftWheelUp: return (2, 0, 0x01)
        case .shiftWheelDown: return (2, 0, 0xFF)
        case .altWheelUp: return (4, 0, 0x01)
        case .altWheelDown: return (4, 0, 0xFF)
        }
    }
}

public enum Action: Equatable, Hashable, Sendable {
    case keys([KeyStroke])  // one stroke = combo, several = macro
    case media(UInt16)      // HID consumer-page usage
    case mouse(MouseAction)
}

public enum LEDColor: UInt8, CaseIterable, Codable, Sendable {
    case red = 1, orange, yellow, green, cyan, blue, purple
}

public struct LEDSetting: Equatable, Hashable, Sendable {
    public var mode: UInt8  // 0...5
    public var color: LEDColor
    public init(mode: UInt8, color: LEDColor) {
        self.mode = mode
        self.color = color
    }
    public static let modes: [UInt8] = [0, 1, 2, 3, 4, 5]
}

public enum ProtocolError: Error, CustomStringConvertible, Equatable {
    case invalidLayer(UInt8)
    case tooManyKeyStrokes(Int)
    case emptyMacro
    case emptyStep(Int)
    case invalidMedia(UInt16)
    case invalidLEDMode(UInt8)

    public var description: String {
        switch self {
        case .invalidLayer(let l): return "la capa \(l) está fuera de 1...3"
        case .tooManyKeyStrokes(let n): return "la macro tiene \(n) pasos; el teclado guarda como máximo \(AX18.maxKeyStrokes)"
        case .emptyMacro: return "una acción de teclado necesita al menos un paso"
        case .emptyStep(let i): return "el paso \(i + 1) no tiene tecla ni modificadores"
        case .invalidMedia(let u): return String(format: "la acción multimedia 0x%04X está fuera de 0x0001...0x02FF", u)
        case .invalidLEDMode(let m): return "el modo LED \(m) está fuera de 0...5"
        }
    }
}

public enum Report {
    /// Asks the device for its layout. The reply carries the key count at byte 2 and the knob count at byte 3.
    public static func query() -> [UInt8] { make([0xFB, 0xFB, 0xFB]) }

    /// Persists the records sent for the current layer.
    public static func save() -> [UInt8] { make([0xFD, 0xFE, 0xFF]) }

    public static func binding(_ key: PhysicalKey, layer: UInt8, action: Action) throws -> [UInt8] {
        try check(layer)
        var rec = [UInt8](repeating: 0, count: AX18.recordLength)
        rec[0] = 0xFD
        rec[1] = key.rawValue
        rec[2] = layer
        switch action {
        case .keys(let strokes):
            guard !strokes.isEmpty else { throw ProtocolError.emptyMacro }
            guard strokes.count <= AX18.maxKeyStrokes else { throw ProtocolError.tooManyKeyStrokes(strokes.count) }
            if let i = strokes.firstIndex(where: \.isEmpty) { throw ProtocolError.emptyStep(i) }
            rec[3] = 1
            rec[9] = UInt8(strokes.count)
            for (i, s) in strokes.enumerated() {
                rec[10 + 2 * i] = s.modifiers.rawValue
                rec[11 + 2 * i] = s.key
            }
        case .media(let usage):
            guard (1...AX18.maxConsumerUsage).contains(usage) else { throw ProtocolError.invalidMedia(usage) }
            // The vendor app stores the 16-bit usage little-endian and bumps the count by 2.
            rec[3] = 2
            rec[9] = 2
            rec[10] = UInt8(usage & 0xFF)
            rec[11] = UInt8(usage >> 8)
        case .mouse(let m):
            let b = m.bytes
            rec[3] = 3
            rec[9] = 1
            rec[10] = b.mod
            rec[11] = b.buttons
            rec[14] = b.wheel
        }
        return make(rec)
    }

    public static func led(_ led: LEDSetting, layer: UInt8) throws -> [UInt8] {
        try check(layer)
        guard LEDSetting.modes.contains(led.mode) else { throw ProtocolError.invalidLEDMode(led.mode) }
        var rec = [UInt8](repeating: 0, count: AX18.recordLength)
        rec[0] = 0xFE
        rec[1] = 0xB0
        rec[2] = layer
        rec[3] = 8
        rec[9] = 1
        rec[11] = (led.color.rawValue << 4) | led.mode
        return make(rec)
    }

    private static func check(_ layer: UInt8) throws {
        guard AX18.layers.contains(layer) else { throw ProtocolError.invalidLayer(layer) }
    }

    private static func make(_ payload: [UInt8]) -> [UInt8] {
        var r = [UInt8](repeating: 0, count: AX18.reportLength)
        r[0] = AX18.reportID
        for (i, b) in payload.enumerated() { r[1 + i] = b }
        return r
    }
}

/// Layout reported by the device in reply to `Report.query()`.
public struct DeviceLayout: Equatable, Sendable {
    public var keys: Int
    public var knobs: Int

    /// `raw` is the input report as delivered by IOKit / hidapi: `03 FB <keys> <knobs> …`.
    public init?(reply raw: [UInt8]) {
        guard DeviceLayout.isQueryReply(raw) else { return nil }
        keys = Int(raw[2])
        knobs = Int(raw[3])
    }

    public static func isQueryReply(_ raw: [UInt8]) -> Bool {
        raw.count >= 4 && raw[0] == AX18.reportID && raw[1] == 0xFB
    }

    public var isSupported: Bool {
        keys == AX18.expectedLayout.keys && knobs == AX18.expectedLayout.knobs
    }
}

public enum Hex {
    public static func string(_ bytes: [UInt8], trimTrailingZeros: Bool = true) -> String {
        var slice = bytes[...]
        if trimTrailingZeros {
            while slice.count > 1, slice.last == 0 { slice = slice.dropLast() }
        }
        return slice.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
