// Key, modifier and media tables. Usages are standard USB HID (Keyboard page 0x07,
// Consumer page 0x0C); the vendor app's own table (Widget+0xFF0) uses the same values.

import Foundation

public struct Modifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let ctrl = Modifiers(rawValue: 0x01)
    public static let shift = Modifiers(rawValue: 0x02)
    public static let alt = Modifiers(rawValue: 0x04)
    public static let cmd = Modifiers(rawValue: 0x08)
    public static let rightCtrl = Modifiers(rawValue: 0x10)
    public static let rightShift = Modifiers(rawValue: 0x20)
    public static let rightAlt = Modifiers(rawValue: 0x40)
    public static let rightCmd = Modifiers(rawValue: 0x80)

    /// Syntax name, glyph, flag. Order is the macOS display order (⌃⌥⇧⌘).
    public static let table: [(name: String, glyph: String, flag: Modifiers)] = [
        ("ctrl", "⌃", .ctrl), ("alt", "⌥", .alt), ("shift", "⇧", .shift), ("cmd", "⌘", .cmd),
        ("rctrl", "⌃", .rightCtrl), ("ralt", "⌥", .rightAlt), ("rshift", "⇧", .rightShift), ("rcmd", "⌘", .rightCmd),
    ]

    static let aliases: [String: Modifiers] = [
        "ctrl": .ctrl, "control": .ctrl, "shift": .shift, "alt": .alt, "opt": .alt, "option": .alt,
        "cmd": .cmd, "command": .cmd, "gui": .cmd, "win": .cmd, "meta": .cmd,
        "rctrl": .rightCtrl, "rshift": .rightShift, "ralt": .rightAlt, "ropt": .rightAlt, "rcmd": .rightCmd,
    ]

    public var glyphs: String {
        Modifiers.table.filter { contains($0.flag) }.map(\.glyph).joined()
    }

    public var syntaxNames: [String] {
        Modifiers.table.filter { contains($0.flag) }.map(\.name)
    }
}

public enum KeyTable {
    /// Canonical syntax name, HID usage, display label.
    public static let keys: [(name: String, usage: UInt8, label: String)] = {
        var t: [(String, UInt8, String)] = []
        for (i, c) in "abcdefghijklmnopqrstuvwxyz".enumerated() {
            t.append((String(c), UInt8(0x04 + i), String(c).uppercased()))
        }
        for (i, c) in "1234567890".enumerated() {
            t.append((String(c), UInt8(0x1E + i), String(c)))
        }
        t += [
            ("enter", 0x28, "⏎"), ("esc", 0x29, "esc"), ("backspace", 0x2A, "⌫"), ("tab", 0x2B, "⇥"),
            ("space", 0x2C, "espacio"), ("-", 0x2D, "-"), ("=", 0x2E, "="), ("[", 0x2F, "["), ("]", 0x30, "]"),
            ("\\", 0x31, "\\"), (";", 0x33, ";"), ("'", 0x34, "'"), ("`", 0x35, "`"), (",", 0x36, ","),
            (".", 0x37, "."), ("/", 0x38, "/"), ("capslock", 0x39, "⇪"),
        ]
        for i in 0..<12 { t.append(("f\(i + 1)", UInt8(0x3A + i), "F\(i + 1)")) }
        t += [
            ("printscreen", 0x46, "impr"), ("scrolllock", 0x47, "scroll"), ("pause", 0x48, "pausa"),
            ("insert", 0x49, "ins"), ("home", 0x4A, "inicio"), ("pageup", 0x4B, "re pág"), ("delete", 0x4C, "⌦"),
            ("end", 0x4D, "fin"), ("pagedown", 0x4E, "av pág"), ("right", 0x4F, "→"), ("left", 0x50, "←"),
            ("down", 0x51, "↓"), ("up", 0x52, "↑"), ("numlock", 0x53, "num"),
            // Keypad names are spelled out: "+" is the combo separator of the syntax.
            ("kpdiv", 0x54, "num /"), ("kpmul", 0x55, "num *"), ("kpminus", 0x56, "num -"), ("kpplus", 0x57, "num +"),
            ("kpenter", 0x58, "num ⏎"),
        ]
        for i in 0..<9 { t.append(("kp\(i + 1)", UInt8(0x59 + i), "num \(i + 1)")) }
        t += [("kp0", 0x62, "num 0"), ("kpdot", 0x63, "num ."), ("menu", 0x65, "menú"), ("kpequal", 0x67, "num =")]
        for i in 0..<12 { t.append(("f\(i + 13)", UInt8(0x68 + i), "F\(i + 13)")) }
        return t
    }()

    static let aliases: [String: UInt8] = [
        "return": 0x28, "escape": 0x29, "minus": 0x2D, "equal": 0x2E, "comma": 0x36, "period": 0x37,
        "slash": 0x38, "semicolon": 0x33, "quote": 0x34, "grave": 0x35, "backslash": 0x31,
        "leftbracket": 0x2F, "rightbracket": 0x30, "del": 0x4C, "forwarddelete": 0x4C, "pgup": 0x4B, "pgdn": 0x4E,
    ]

    public static func usage(named name: String) -> UInt8? {
        let n = name.lowercased()
        if let k = keys.first(where: { $0.name == n }) { return k.usage }
        return aliases[n]
    }

    public static func name(for usage: UInt8) -> String? {
        keys.first(where: { $0.usage == usage })?.name
    }

    public static func label(for usage: UInt8) -> String {
        keys.first(where: { $0.usage == usage })?.label ?? String(format: "0x%02X", usage)
    }
}

public enum MediaTable {
    /// Syntax name, consumer usage, label (Spanish UI), short cap label.
    public static let items: [(name: String, usage: UInt16, label: String, short: String)] = [
        ("playpause", 0x00CD, "Play/Pausa", "⏯"),
        ("next", 0x00B5, "Siguiente", "⏭"),
        ("prev", 0x00B6, "Anterior", "⏮"),
        ("stop", 0x00B7, "Stop", "⏹"),
        ("mute", 0x00E2, "Silencio", "MUTE"),
        ("volup", 0x00E9, "Vol +", "VOL+"),
        ("voldown", 0x00EA, "Vol −", "VOL−"),
        ("brightup", 0x006F, "Brillo +", "BRI+"),
        ("brightdown", 0x0070, "Brillo −", "BRI−"),
        ("calculator", 0x0192, "Calculadora", "CALC"),
        ("email", 0x018A, "Correo", "MAIL"),
        ("mycomputer", 0x0194, "Mi equipo", "PC"),
        ("mediaselect", 0x0183, "Reproductor", "PLAYER"),
        ("home", 0x0223, "Inicio web", "HOME"),
        ("back", 0x0224, "Atrás", "◁"),
        ("forward", 0x0225, "Adelante", "▷"),
        ("refresh", 0x0227, "Recargar", "↻"),
    ]

    public static func usage(named name: String) -> UInt16? {
        items.first(where: { $0.name == name.lowercased() })?.usage
    }

    public static func item(for usage: UInt16) -> (name: String, usage: UInt16, label: String, short: String)? {
        items.first(where: { $0.usage == usage })
    }
}

public extension MouseAction {
    var syntaxName: String {
        switch self {
        case .leftClick: return "left"
        case .rightClick: return "right"
        case .middleClick: return "middle"
        case .wheelUp: return "wheelup"
        case .wheelDown: return "wheeldown"
        case .ctrlWheelUp: return "ctrl+wheelup"
        case .ctrlWheelDown: return "ctrl+wheeldown"
        case .shiftWheelUp: return "shift+wheelup"
        case .shiftWheelDown: return "shift+wheeldown"
        case .altWheelUp: return "alt+wheelup"
        case .altWheelDown: return "alt+wheeldown"
        }
    }

    var label: String {
        switch self {
        case .leftClick: return "Clic izq."
        case .rightClick: return "Clic der."
        case .middleClick: return "Clic central"
        case .wheelUp: return "Rueda ↑"
        case .wheelDown: return "Rueda ↓"
        case .ctrlWheelUp: return "⌃ + rueda ↑"
        case .ctrlWheelDown: return "⌃ + rueda ↓"
        case .shiftWheelUp: return "⇧ + rueda ↑"
        case .shiftWheelDown: return "⇧ + rueda ↓"
        case .altWheelUp: return "⌥ + rueda ↑"
        case .altWheelDown: return "⌥ + rueda ↓"
        }
    }

    var short: String {
        switch self {
        case .leftClick: return "CLIC◧"
        case .rightClick: return "CLIC◨"
        case .middleClick: return "CLIC▣"
        case .wheelUp, .ctrlWheelUp, .shiftWheelUp, .altWheelUp: return "RUEDA↑"
        case .wheelDown, .ctrlWheelDown, .shiftWheelDown, .altWheelDown: return "RUEDA↓"
        }
    }
}

public extension LEDSetting {
    /// What each mode did on a real AX18 (PID 0x8851), observed by hand on 2026-12-10.
    /// The vendor app only calls them "LED Mode0..5". The knob has no light in any mode.
    static func modeLabel(_ mode: UInt8) -> String {
        switch mode {
        case 0: return "Apagado"
        case 1: return "Al pulsar"
        case 2: return "Al pulsar"
        case 3: return "Al pulsar + respira"
        case 4: return "Fijo, color"
        case 5: return "Fijo, blanco"
        default: return "Modo \(mode)"
        }
    }

    /// Mode 5 is always white; the colour only matters in the other modes.
    static func usesColor(_ mode: UInt8) -> Bool { mode != 5 }
}

public extension LEDColor {
    var syntaxName: String {
        switch self {
        case .red: return "red"
        case .orange: return "orange"
        case .yellow: return "yellow"
        case .green: return "green"
        case .cyan: return "cyan"
        case .blue: return "blue"
        case .purple: return "purple"
        }
    }

    var label: String {
        switch self {
        case .red: return "Rojo"
        case .orange: return "Naranja"
        case .yellow: return "Amarillo"
        case .green: return "Verde"
        case .cyan: return "Cian"
        case .blue: return "Azul"
        case .purple: return "Morado"
        }
    }

    init?(syntaxName: String) {
        guard let c = LEDColor.allCases.first(where: { $0.syntaxName == syntaxName.lowercased() }) else { return nil }
        self = c
    }
}

/// macOS virtual key code (kVK_*) → HID keyboard usage, for capturing keys in the app.
public enum MacKeyCode {
    public static let toUsage: [UInt16: UInt8] = [
        0: 0x04, 1: 0x16, 2: 0x07, 3: 0x09, 4: 0x0B, 5: 0x0A, 6: 0x1D, 7: 0x1B, 8: 0x06, 9: 0x19,
        11: 0x05, 12: 0x14, 13: 0x1A, 14: 0x08, 15: 0x15, 16: 0x1C, 17: 0x17, 18: 0x1E, 19: 0x1F,
        20: 0x20, 21: 0x21, 22: 0x23, 23: 0x22, 24: 0x2E, 25: 0x26, 26: 0x24, 27: 0x2D, 28: 0x25,
        29: 0x27, 30: 0x30, 31: 0x12, 32: 0x18, 33: 0x2F, 34: 0x0C, 35: 0x13, 36: 0x28, 37: 0x0F,
        38: 0x0D, 39: 0x34, 40: 0x0E, 41: 0x33, 42: 0x31, 43: 0x36, 44: 0x38, 45: 0x11, 46: 0x10,
        47: 0x37, 48: 0x2B, 49: 0x2C, 50: 0x35, 51: 0x2A, 53: 0x29, 57: 0x39,
        64: 0x6C, 65: 0x63, 67: 0x55, 69: 0x57, 71: 0x53, 75: 0x54, 76: 0x58, 78: 0x56, 79: 0x6D,
        80: 0x6E, 81: 0x67, 82: 0x62, 83: 0x59, 84: 0x5A, 85: 0x5B, 86: 0x5C, 87: 0x5D, 88: 0x5E,
        89: 0x5F, 90: 0x6F, 91: 0x60, 92: 0x61,
        96: 0x3E, 97: 0x3F, 98: 0x40, 99: 0x3C, 100: 0x41, 101: 0x42, 103: 0x44, 105: 0x68,
        106: 0x6B, 107: 0x69, 109: 0x43, 111: 0x45, 113: 0x6A, 114: 0x49, 115: 0x4A, 116: 0x4B,
        117: 0x4C, 118: 0x3D, 119: 0x4D, 120: 0x3B, 121: 0x4E, 122: 0x3A, 123: 0x50, 124: 0x4F,
        125: 0x51, 126: 0x52,
    ]

    /// HID usage → macOS virtual key code (inverse of `toUsage`).
    public static let fromUsage: [UInt8: UInt16] = {
        var m: [UInt8: UInt16] = [:]
        for (code, usage) in toUsage where m[usage] == nil || code < m[usage]! { m[usage] = code }
        return m
    }()

    /// macOS key codes of the modifier keys, in the order they are pressed.
    public static let modifierKeys: [(flag: Modifiers, code: UInt16)] = [
        (.ctrl, 59), (.alt, 58), (.shift, 56), (.cmd, 55),
        (.rightCtrl, 62), (.rightAlt, 61), (.rightShift, 60), (.rightCmd, 54),
    ]
}
