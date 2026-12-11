import AX18Core
import SwiftUI

enum EditorTab: String, CaseIterable {
    case keys = "TECLA", media = "MEDIA", mouse = "MOUSE"

    static func of(_ a: Action?) -> EditorTab {
        switch a {
        case .media: return .media
        case .mouse: return .mouse
        default: return .keys
        }
    }
}

struct PanelFrame<Content: View>: View {
    let accent: Color
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .background(Chamfer(cut: 12).fill(Theme.bg2.opacity(0.96)))
            .overlay(Chamfer(cut: 12).stroke(accent, lineWidth: 1))
            .shadow(color: accent.opacity(0.4), radius: 14)
    }
}

struct EditorPanel: View {
    @EnvironmentObject var store: AppStore
    let key: PhysicalKey
    // Kept in the store: @State is a macro in this SDK and the Command Line Tools lack its plugin.
    private var tab: EditorTab { store.editorTab }

    var body: some View {
        let action = store.action(key)
        PanelFrame(accent: Theme.pink) {
            HStack {
                Eyebrow(text: "\(Geo.longName(key)) · \(store.editingTitle)", color: Theme.pink)
                Spacer()
                if let action { Tag(text: ActionLabel.kindTag(action)) }
            }
            Text(action.map(ActionLabel.long) ?? "Sin cambiar")
                .font(Theme.display(21))
                .foregroundStyle(action == nil ? Theme.faint : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            tabs
            switch tab {
            case .keys: KeysEditor(key: key)
            case .media: MediaGrid(key: key)
            case .mouse: MouseGrid(key: key)
            }
            HStack(alignment: .center) {
                Text(action == nil ? (store.softMode ? "Sin acción en este perfil." : "Al escribir, esta tecla conserva lo que ya tenga el teclado.") : "")
                    .font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Chip(text: "NO CAMBIAR ESTA TECLA") { store.set(nil, for: key) }
                    .disabled(action == nil)
                    .opacity(action == nil ? 0.4 : 1)
                    .help("Deja de enviar esta tecla; el teclado no tiene un comando para borrarla")
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(EditorTab.allCases, id: \.self) { t in
                Button { store.editorTab = t; store.stopCapture() } label: {
                    Text(t.rawValue)
                        .font(Theme.mono(10.5, .semibold))
                        .tracking(1.4)
                        .foregroundStyle(tab == t ? Theme.pink : Theme.faint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) { Rectangle().fill(tab == t ? Theme.pink : .clear).frame(height: 2) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

struct KeysEditor: View {
    @EnvironmentObject var store: AppStore
    let key: PhysicalKey

    private let modifierChips: [(String, Modifiers)] = [("⌃ CTRL", .ctrl), ("⌥ OPT", .alt), ("⇧ SHIFT", .shift), ("⌘ CMD", .cmd)]

    var body: some View {
        let steps = store.steps(key)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Eyebrow(text: steps.count > 1 ? "Macro" : "Combinación")
                Spacer()
                Text("\(steps.count) / \(AX18.maxKeyStrokes) PASOS").font(Theme.mono(9)).foregroundStyle(Theme.faint)
            }
            if steps.isEmpty {
                Text("Captura una combinación o usa los modificadores.")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.faint)
            } else {
                FlowRows(items: Array(steps.enumerated()), spacing: 6) { pair in
                    Chip(text: String(format: "%02d · %@  ×", pair.offset + 1, ActionLabel.stroke(pair.element)), on: true) {
                        store.removeStep(pair.offset, on: key)
                    }
                    .help("Quitar este paso")
                }
            }
            Eyebrow(text: "Modificadores del último paso")
            HStack(spacing: 6) {
                ForEach(modifierChips, id: \.0) { label, m in
                    Chip(text: label, on: steps.last?.modifiers.contains(m) ?? false) { store.toggleModifier(m, on: key) }
                }
            }
            if let mode = store.capturing {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(mode == .replace ? "Pulsa la combinación…" : "Pulsa la tecla del nuevo paso…")
                            .font(Theme.mono(11)).foregroundStyle(Theme.cyan)
                        Text(store.captureHint ?? "esc cancela · ⌘⇧4 y similares: escríbelos abajo")
                            .font(Theme.mono(9)).foregroundStyle(store.captureHint == nil ? Theme.faint : Theme.pink)
                    }
                    Spacer()
                    Chip(text: "CANCELAR") { store.stopCapture() }
                }
                .padding(10)
                .overlay(Rectangle().stroke(Theme.cyan, lineWidth: 1))
            } else {
                HStack(spacing: 6) {
                    Chip(text: "● CAPTURAR COMBO", accent: Theme.pink) { store.startCapture(.replace) }
                    Chip(text: "+ PASO", dashed: true) { store.startCapture(.append) }
                        .disabled(steps.count >= AX18.maxKeyStrokes)
                }
            }
            typed
        }
    }

    /// Shortcuts macOS keeps for itself (⌘⇧3/4/5, ⌃↑…) never reach the capture: type them.
    private var typed: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                TextField("o escribe: cmd+shift+4", text: $store.comboText)
                    .textFieldStyle(.plain)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Chamfer(cut: 5).fill(Theme.well))
                    .overlay(Chamfer(cut: 5).stroke(store.comboError == nil ? Theme.line : Theme.pink, lineWidth: 1))
                    .onSubmit { store.applyComboText(append: false) }
                Chip(text: "USAR") { store.applyComboText(append: false) }
                    .help("Reemplaza la acción. Varios pasos separados por coma: cmd+space, t, enter")
                Chip(text: "+", dashed: true) { store.applyComboText(append: true) }
                    .help("Agregar como paso de macro")
            }
            Text(store.comboError ?? "Para atajos que macOS no deja capturar (⌘⇧3, ⌘⇧4, ⌘⇧5…).")
                .font(Theme.mono(9))
                .foregroundStyle(store.comboError == nil ? Theme.faint : Theme.pink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MediaGrid: View {
    @EnvironmentObject var store: AppStore
    let key: PhysicalKey

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(MediaTable.items, id: \.usage) { item in
                let on = store.action(key) == .media(item.usage)
                Button { store.set(.media(item.usage), for: key) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.label).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(on ? Theme.pink : Theme.ink)
                        Text(String(format: "0x%04X", item.usage)).font(Theme.mono(8.5)).foregroundStyle(Theme.faint)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .background(Chamfer(cut: 5).fill(Theme.well))
                    .overlay(Chamfer(cut: 5).stroke(on ? Theme.pink : Theme.line, lineWidth: 1))
                    .shadow(color: on ? Theme.pink.opacity(0.45) : .clear, radius: 7)
                    .contentShape(Chamfer(cut: 5))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct MouseGrid: View {
    @EnvironmentObject var store: AppStore
    let key: PhysicalKey

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: 6) {
            ForEach(MouseAction.allCases, id: \.self) { m in
                let on = store.action(key) == .mouse(m)
                Button { store.set(.mouse(m), for: key) } label: {
                    Text(m.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(on ? Theme.yellow : Theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(Chamfer(cut: 5).fill(Theme.well))
                        .overlay(Chamfer(cut: 5).stroke(on ? Theme.yellow : Theme.line, lineWidth: 1))
                        .contentShape(Chamfer(cut: 5))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct LEDPanel: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        let led = store.layerConfig.led
        PanelFrame(accent: Theme.green) {
            HStack {
                Eyebrow(text: store.softMode ? "LED · todos los perfiles" : "LED · capa \(store.layer)", color: Theme.green)
                Spacer()
                Tag(text: "LED")
            }
            Text(led.map { title($0) } ?? "Sin cambiar")
                .font(Theme.display(21))
                .foregroundStyle(led == nil ? Theme.faint : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Eyebrow(text: "Modo")
            VStack(alignment: .leading, spacing: 6) {
                ForEach(LEDSetting.modes, id: \.self) { m in
                    Chip(text: "\(m) · \(LEDSetting.modeLabel(m).uppercased())", on: led?.mode == m, accent: Theme.green) {
                        store.setLED(mode: m)
                    }
                }
            }
            Eyebrow(text: LEDSetting.usesColor(led?.mode ?? 1) ? "Color" : "Color (el modo 5 siempre es blanco)")
            HStack(spacing: 8) {
                ForEach(LEDColor.allCases, id: \.self) { c in
                    Button { store.setLED(color: c) } label: {
                        Chamfer(cut: 5)
                            .fill(Theme.ledColor(c))
                            .frame(width: 28, height: 28)
                            .overlay(Chamfer(cut: 5).stroke(led?.color == c ? Theme.ink : .clear, lineWidth: 2))
                            .shadow(color: led?.color == c ? Theme.ledColor(c) : .clear, radius: 8)
                    }
                    .buttonStyle(.plain)
                    .help(c.label)
                }
            }
            Text("Modos observados en un AX18 real; la perilla no tiene luz. Sin configurar, el teclado conserva su luz actual.")
                .font(.system(size: 11)).foregroundStyle(Theme.faint)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Chip(text: "NO CAMBIAR LA LUZ") { store.clearLED() }
                    .disabled(led == nil)
                    .opacity(led == nil ? 0.4 : 1)
            }
        }
    }

    private func title(_ led: LEDSetting) -> String {
        let mode = LEDSetting.modeLabel(led.mode)
        return LEDSetting.usesColor(led.mode) && led.mode != 0 ? "\(mode) · \(led.color.label)" : mode
    }
}

/// Minimal wrapping row layout (macOS 13 Layout API).
struct FlowRows<Item, Cell: View>: View {
    let items: [Item]
    var spacing: CGFloat = 6
    @ViewBuilder let cell: (Item) -> Cell

    var body: some View {
        Flow(spacing: spacing) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in cell(item) }
        }
    }
}

struct Flow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
        return CGSize(width: width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
    }
}
