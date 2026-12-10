// Text syntax for actions, used in profile JSON and by the CLI.
//
//   "cmd+c"                       one combo (keyboard)
//   ["cmd+space", "t", "enter"]   macro: one combo per step, up to 20
//   "shift"                       a modifier alone
//   "media:volup"                 consumer usage by name, or "media:0x00e9"
//   "mouse:left" | "mouse:ctrl+wheelup" ...

import Foundation

public enum SyntaxError: Error, CustomStringConvertible, Equatable {
    case empty
    case unknownKey(String)
    case unknownMedia(String)
    case unknownMouse(String)
    case tooManySteps(Int)

    public var description: String {
        switch self {
        case .empty: return "acción vacía"
        case .unknownKey(let k): return "tecla desconocida: \"\(k)\""
        case .unknownMedia(let m): return "acción multimedia desconocida: \"\(m)\""
        case .unknownMouse(let m): return "acción de mouse desconocida: \"\(m)\""
        case .tooManySteps(let n): return "la macro tiene \(n) pasos; máximo \(AX18.maxKeyStrokes)"
        }
    }
}

public enum ActionSyntax {
    public static func parse(_ text: String) throws -> Action {
        let s = text.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { throw SyntaxError.empty }
        let lower = s.lowercased()
        if lower.hasPrefix("media:") {
            let arg = lower.dropFirst("media:".count).trimmingCharacters(in: .whitespaces)
            if arg.hasPrefix("0x"), let v = UInt16(arg.dropFirst(2), radix: 16), (1...AX18.maxConsumerUsage).contains(v) {
                return .media(v)
            }
            guard let u = MediaTable.usage(named: arg) else { throw SyntaxError.unknownMedia(arg) }
            return .media(u)
        }
        if lower.hasPrefix("mouse:") {
            let arg = lower.dropFirst("mouse:".count).filter { !$0.isWhitespace }
            guard let m = MouseAction.allCases.first(where: { $0.syntaxName == arg }) else { throw SyntaxError.unknownMouse(arg) }
            return .mouse(m)
        }
        return .keys([try parseStroke(s)])
    }

    public static func parse(sequence: [String]) throws -> Action {
        guard !sequence.isEmpty else { throw SyntaxError.empty }
        guard sequence.count <= AX18.maxKeyStrokes else { throw SyntaxError.tooManySteps(sequence.count) }
        return .keys(try sequence.map(parseStroke))
    }

    public static func parseStroke(_ text: String) throws -> KeyStroke {
        let parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        var mods: Modifiers = []
        var key: UInt8 = 0
        for (i, p) in parts.enumerated() {
            if p.isEmpty { throw SyntaxError.unknownKey(text) }
            let isLast = i == parts.count - 1
            if isLast, let u = KeyTable.usage(named: p) {
                key = u
            } else if isLast, p.hasPrefix("0x"), let u = UInt8(p.dropFirst(2), radix: 16), u != 0 {
                key = u  // raw HID usage, as written by format(stroke:) for unnamed keys
            } else if let m = Modifiers.aliases[p] {
                mods.insert(m)
            } else {
                throw SyntaxError.unknownKey(p)
            }
        }
        return KeyStroke(modifiers: mods, key: key)
    }

    /// Returns one string for a single action, or several for a macro.
    public static func format(_ action: Action) -> [String] {
        switch action {
        case .keys(let strokes): return strokes.map(format(stroke:))
        case .media(let u):
            if let item = MediaTable.item(for: u) { return ["media:\(item.name)"] }
            return [String(format: "media:0x%04x", u)]
        case .mouse(let m): return ["mouse:\(m.syntaxName)"]
        }
    }

    public static func format(stroke: KeyStroke) -> String {
        var parts = stroke.modifiers.syntaxNames
        if stroke.key != 0 { parts.append(KeyTable.name(for: stroke.key) ?? String(format: "0x%02x", stroke.key)) }
        return parts.joined(separator: "+")
    }
}

/// Human-readable labels for the app.
public enum ActionLabel {
    public static func stroke(_ s: KeyStroke) -> String {
        let mods = s.modifiers.glyphs
        if s.key == 0 { return mods.isEmpty ? "—" : mods }
        let key = KeyTable.label(for: s.key)
        return mods.isEmpty ? key : "\(mods) + \(key)"
    }

    public static func long(_ a: Action) -> String {
        switch a {
        case .keys(let strokes):
            return strokes.count == 1 ? stroke(strokes[0]) : "Macro · \(strokes.count) pasos"
        case .media(let u):
            return MediaTable.item(for: u)?.label ?? String(format: "Consumer 0x%04X", u)
        case .mouse(let m):
            return m.label
        }
    }

    /// Fits on a key cap.
    public static func short(_ a: Action) -> String {
        switch a {
        case .keys(let strokes):
            guard strokes.count == 1 else { return "M·\(strokes.count)" }
            let s = strokes[0]
            if s.key == 0 { return s.modifiers.glyphs }
            return s.modifiers.glyphs + KeyTable.label(for: s.key)
        case .media(let u):
            return MediaTable.item(for: u)?.short ?? "MEDIA"
        case .mouse(let m):
            return m.short
        }
    }

    public static func kindTag(_ a: Action) -> String {
        switch a {
        case .keys: return "KEY"
        case .media: return "MEDIA"
        case .mouse: return "MOUSE"
        }
    }
}
