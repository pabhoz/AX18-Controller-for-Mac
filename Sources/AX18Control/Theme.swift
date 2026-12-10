import AX18Core
import SwiftUI

/// Cyberpunk palette from design 1b (oklch tokens converted to sRGB).
enum Theme {
    static let bg = Color(hex: 0x0C0E18)
    static let bg2 = Color(hex: 0x141724)
    static let well = Color(hex: 0x0A0C14)
    static let line = Color(hex: 0x3A3F58)
    static let ink = Color(hex: 0xEEF1F7)
    static let dim = Color(hex: 0xA7ADC0)
    static let faint = Color(hex: 0x6D7390)
    static let cyan = Color(hex: 0x4FE0E6)
    static let pink = Color(hex: 0xFF9FD0)
    static let yellow = Color(hex: 0xE6C55A)
    static let green = Color(hex: 0x8FE08A)

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight).width(.condensed)
    }

    static func tagColor(_ tag: String) -> Color {
        switch tag {
        case "MEDIA": return pink
        case "MOUSE": return yellow
        case "LED": return green
        default: return cyan
        }
    }

    static func ledColor(_ c: LEDColor) -> Color {
        switch c {
        case .red: return Color(hex: 0xFF5A5A)
        case .orange: return Color(hex: 0xFF9A3C)
        case .yellow: return Color(hex: 0xFFE14D)
        case .green: return Color(hex: 0x4DE38A)
        case .cyan: return Color(hex: 0x4FE0E6)
        case .blue: return Color(hex: 0x4D7CFF)
        case .purple: return Color(hex: 0xB067FF)
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// Rectangle with two cut corners (top-left, bottom-right).
struct Chamfer: Shape {
    var cut: CGFloat = 7

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + cut, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cut))
        p.addLine(to: CGPoint(x: r.maxX - cut, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + cut))
        p.closeSubpath()
        return p
    }
}

struct Eyebrow: View {
    let text: String
    var color: Color = Theme.faint
    var body: some View {
        Text(text.uppercased())
            .font(Theme.mono(9.5, .semibold))
            .tracking(1.6)
            .foregroundStyle(color)
    }
}

struct Tag: View {
    let text: String
    var body: some View {
        let c = Theme.tagColor(text)
        Text(text)
            .font(Theme.mono(8.5, .bold))
            .tracking(1.2)
            .foregroundStyle(c)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(Rectangle().stroke(c, lineWidth: 1))
    }
}

/// Chamfered chip button.
struct Chip: View {
    let text: String
    var on = false
    var accent: Color = Theme.cyan
    var dashed = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(Theme.mono(11, .semibold))
                .tracking(0.6)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(on ? Theme.bg : Theme.dim)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Chamfer(cut: 6).fill(on ? accent : Theme.bg2))
                .overlay(
                    Chamfer(cut: 6).stroke(on ? accent : Theme.line, style: StrokeStyle(lineWidth: 1, dash: dashed ? [3, 3] : []))
                )
                .contentShape(Chamfer(cut: 6))
        }
        .buttonStyle(.plain)
    }
}

struct GridBackground: View {
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            stride(from: 0, through: size.width, by: 28).forEach { x in
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
            }
            stride(from: 0, through: size.height, by: 28).forEach { y in
                p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.stroke(p, with: .color(Theme.line.opacity(0.25)), lineWidth: 1)
        }
    }
}

struct ScanLines: View {
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            stride(from: 0, through: size.height, by: 3).forEach { y in
                p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.stroke(p, with: .color(.white.opacity(0.022)), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}
