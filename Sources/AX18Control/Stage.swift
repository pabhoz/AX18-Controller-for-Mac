import AX18Core
import SwiftUI

/// Fixed geometry of design 1b: the device at the centre, one callout per control,
/// wires from each control to its callout, and the editor panel on the right.
enum Geo {
    static let stage = CGSize(width: 1030, height: 656)
    static let device = CGPoint(x: 110, y: 200)
    static let calloutSize = CGSize(width: 150, height: 56)
    static let panel = CGPoint(x: 720, y: 116)
    static let panelWidth: CGFloat = 290

    static func callout(_ k: PhysicalKey) -> CGPoint {
        switch k {
        case .key1: return CGPoint(x: 103, y: 56)
        case .key3: return CGPoint(x: 286, y: 56)
        case .knobLeft: return CGPoint(x: 460, y: 110)
        case .key2: return CGPoint(x: 194, y: 420)
        case .knobPress: return CGPoint(x: 380, y: 420)
        case .knobRight: return CGPoint(x: 540, y: 376)
        }
    }

    /// Polyline from the control on the device to its callout.
    static func wire(_ k: PhysicalKey) -> [CGPoint] {
        switch k {
        case .key1: return [CGPoint(x: 177, y: 112), CGPoint(x: 177, y: 241)]
        case .key2: return [CGPoint(x: 269, y: 319), CGPoint(x: 269, y: 420)]
        case .key3: return [CGPoint(x: 361, y: 112), CGPoint(x: 361, y: 241)]
        case .knobLeft: return [CGPoint(x: 513, y: 166), CGPoint(x: 513, y: 243)]
        case .knobPress: return [CGPoint(x: 476, y: 332), CGPoint(x: 476, y: 420)]
        case .knobRight: return [CGPoint(x: 524, y: 299), CGPoint(x: 560, y: 299), CGPoint(x: 560, y: 376)]
        }
    }

    /// From the selected callout's right edge to the editor panel.
    static func link(_ k: PhysicalKey) -> [CGPoint] {
        let c = callout(k)
        let y = c.y + calloutSize.height / 2
        let py = panel.y + 44
        return [CGPoint(x: c.x + calloutSize.width, y: y), CGPoint(x: 700, y: y), CGPoint(x: 700, y: py), CGPoint(x: panel.x, y: py)]
    }

    static func name(_ k: PhysicalKey) -> String {
        switch k {
        case .key1: return "K1"
        case .key2: return "K2"
        case .key3: return "K3"
        case .knobLeft: return "◄ giro"
        case .knobPress: return "● pulsar"
        case .knobRight: return "giro ►"
        }
    }

    static func longName(_ k: PhysicalKey) -> String {
        switch k {
        case .key1: return "Tecla 1"
        case .key2: return "Tecla 2"
        case .key3: return "Tecla 3"
        case .knobLeft: return "Perilla ◄ izq."
        case .knobPress: return "Perilla ● pulsar"
        case .knobRight: return "Perilla der. ►"
        }
    }
}

struct Stage: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        ZStack(alignment: .topLeading) {
            GridBackground()
            DeviceView().offset(x: Geo.device.x, y: Geo.device.y)
            Wires()
            ForEach(PhysicalKey.allCases, id: \.self) { k in
                Callout(key: k).offset(x: Geo.callout(k).x, y: Geo.callout(k).y)
            }
            Group {
                if store.selection == .led {
                    LEDPanel()
                } else if let k = store.selectedKey {
                    EditorPanel(key: k)
                }
            }
            .frame(width: Geo.panelWidth)
            .offset(x: Geo.panel.x, y: Geo.panel.y)

            if store.softMode {
                ProfileBar().offset(x: 20, y: 12)
            }

            LogDrawer()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(20)
            WriteCluster()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(22)
        }
        .frame(width: Geo.stage.width, height: Geo.stage.height, alignment: .topLeading)
        .clipped()
    }
}

struct Wires: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        Canvas { ctx, _ in
            for k in PhysicalKey.allCases {
                let selected = store.selectedKey == k
                ctx.stroke(poly(Geo.wire(k)), with: .color(selected ? Theme.pink : Theme.cyan.opacity(0.5)), lineWidth: 1)
            }
            if let k = store.selectedKey {
                let link = poly(Geo.link(k))
                ctx.stroke(link, with: .color(Theme.pink.opacity(0.35)), lineWidth: 4)
                ctx.stroke(link, with: .color(Theme.pink), lineWidth: 1)
            }
        }
        .frame(width: Geo.stage.width, height: Geo.stage.height)
        .allowsHitTesting(false)
    }

    private func poly(_ pts: [CGPoint]) -> Path {
        var p = Path()
        p.addLines(pts)
        return p
    }
}

struct DeviceView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(spacing: 24) {
            HStack(spacing: 14) {
                KeyCap(key: .key1)
                KeyCap(key: .key2)
                KeyCap(key: .key3)
            }
            Knob()
        }
        .padding(28)
        .background(
            Chamfer(cut: 12).fill(LinearGradient(colors: [Color(hex: 0x1D2133), Color(hex: 0x12141F)], startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(Chamfer(cut: 12).stroke(Theme.line, lineWidth: 1))
    }
}

struct KeyCap: View {
    @EnvironmentObject var store: AppStore
    let key: PhysicalKey

    var body: some View {
        let selected = store.selectedKey == key
        Button { store.select(.control(key)) } label: {
            VStack(spacing: 4) {
                Text(Geo.name(key)).font(Theme.mono(8.5)).tracking(1).foregroundStyle(Theme.faint)
                Text(store.action(key).map(ActionLabel.short) ?? "—")
                    .font(Theme.display(16))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(selected ? Theme.pink : Theme.ink)
            }
            .padding(.horizontal, 6)
            .frame(width: 78, height: 78)
            .background(Rectangle().fill(Color(hex: 0x0B0D15)))
            .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.35)).frame(height: 5) }
            .overlay(Rectangle().stroke(selected ? Theme.pink : Theme.line, lineWidth: 1))
            .shadow(color: selected ? Theme.pink.opacity(0.5) : .clear, radius: 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The knob: click the left / right halves to edit the turns, the centre for the press.
struct Knob: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        let knobSelected = [PhysicalKey.knobLeft, .knobPress, .knobRight].contains(store.selectedKey ?? .key1)
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0x2A2E42), Color(hex: 0x0E1019)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 2, endRadius: 70))
            Circle().stroke(Theme.line, lineWidth: 1)
            Circle().inset(by: 10).stroke(Theme.pink.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            Rectangle().fill(Theme.pink).frame(width: 3, height: 14).shadow(color: Theme.pink, radius: 4)
                .offset(y: -36)
            Text(knobLabel).font(Theme.display(11)).tracking(1).foregroundStyle(Theme.pink)
            HStack(spacing: 0) {
                zone(.knobLeft).frame(width: 30)
                zone(.knobPress)
                zone(.knobRight).frame(width: 30)
            }
        }
        .frame(width: 104, height: 104)
        .clipShape(Circle())
        .shadow(color: knobSelected ? Theme.pink.opacity(0.55) : .clear, radius: 10)
        .overlay(Circle().stroke(knobSelected ? Theme.pink : .clear, lineWidth: 1))
    }

    private var knobLabel: String {
        switch store.selectedKey {
        case .knobLeft: return "◄"
        case .knobRight: return "►"
        default: return store.action(.knobPress).map(ActionLabel.short) ?? "●"
        }
    }

    private func zone(_ k: PhysicalKey) -> some View {
        Color.white.opacity(0.001)
            .contentShape(Rectangle())
            .onTapGesture { store.select(.control(k)) }
            .help(Geo.name(k))
    }
}

struct Callout: View {
    @EnvironmentObject var store: AppStore
    let key: PhysicalKey

    var body: some View {
        let selected = store.selectedKey == key
        let action = store.action(key)
        Button { store.select(.control(key)) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Eyebrow(text: Geo.name(key), color: selected ? Theme.pink : Theme.faint)
                    Spacer(minLength: 4)
                    if let action { Tag(text: ActionLabel.kindTag(action)) }
                }
                Text(action.map(ActionLabel.long) ?? "Sin cambiar")
                    .font(Theme.display(15))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(action == nil ? Theme.faint : Theme.ink)
            }
            .padding(.horizontal, 12)
            .frame(width: Geo.calloutSize.width, height: Geo.calloutSize.height, alignment: .leading)
            .background(Chamfer(cut: 7).fill(Theme.bg2.opacity(0.92)))
            .overlay(Chamfer(cut: 7).stroke(selected ? Theme.pink : Theme.line, lineWidth: 1))
            .shadow(color: selected ? Theme.pink.opacity(0.45) : .clear, radius: 9)
            .contentShape(Chamfer(cut: 7))
        }
        .buttonStyle(.plain)
    }
}

struct WriteCluster: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if let err = store.lastError {
                Text("✕ " + err)
                    .font(Theme.mono(10.5))
                    .foregroundStyle(Theme.pink)
                    .frame(maxWidth: 360, alignment: .trailing)
                    .multilineTextAlignment(.trailing)
            }
            if store.softMode && !store.accessibilityOK {
                HStack(spacing: 8) {
                    Text("macOS aún no deja que la app pulse teclas por ti")
                        .font(Theme.mono(10.5)).foregroundStyle(Theme.yellow)
                    Chip(text: "DAR PERMISO", accent: Theme.yellow) { store.requestAccessibility() }
                        .help("Ajustes del Sistema › Privacidad y seguridad › Accesibilidad › AX18 Controller")
                }
            }
            HStack(spacing: 12) {
                if let busy = store.busy {
                    Text(busy).font(Theme.mono(11)).tracking(0.8).foregroundStyle(Theme.cyan)
                } else if store.softMode {
                    Text(store.changeCount > 0
                         ? "● falta programar el teclado para los perfiles"
                         : "✓ perfiles activos · cambios al instante")
                        .font(Theme.mono(11)).foregroundStyle(store.changeCount > 0 ? Theme.pink : Theme.faint)
                } else if store.bridgeLeftovers > 0 {
                    Text("● \(store.bridgeLeftovers) controles aún envían F13–F20: asígnales una acción")
                        .font(Theme.mono(11)).foregroundStyle(Theme.yellow)
                        .help("Quedaron del modo perfiles en capas que este perfil no asigna; sin la app no hacen nada")
                } else if store.changeCount > 0 {
                    Text("● \(store.changeCount) \(store.changeCount == 1 ? "cambio" : "cambios") sin escribir")
                        .font(Theme.mono(11)).foregroundStyle(Theme.pink)
                } else {
                    Text("✓ el teclado tiene todo lo asignado").font(Theme.mono(11)).foregroundStyle(Theme.faint)
                }
                Button { store.write() } label: {
                    Text(store.dryRun ? "VER BYTES ▸" : store.softMode ? "PROGRAMAR ▸" : "ESCRIBIR ▸")
                        .font(Theme.mono(12, .bold))
                        .tracking(1.6)
                        .foregroundStyle(Theme.bg)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(Chamfer(cut: 7).fill(store.dryRun ? Theme.yellow : Theme.pink))
                        .shadow(color: (store.dryRun ? Theme.yellow : Theme.pink).opacity(0.5), radius: 11)
                        .contentShape(Chamfer(cut: 7))
                }
                .buttonStyle(.plain)
                .disabled(!store.canWrite)
                .opacity(store.canWrite ? 1 : 0.45)
                .help(!store.canWrite ? "Conecta un AX18 de 3 teclas + 1 perilla para escribir"
                    : store.softMode
                    ? "Programa una sola vez el teclado para que cada control envíe F13, F16–F20 en las 3 capas; la app los traduce según el perfil (⌘⏎)"
                    : "Reescribe las capas con cambios pendientes (⌘⏎). Las teclas sin cambiar conservan lo que tengan."
                    )
            }
        }
    }
}

struct LogDrawer: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.showLog {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(store.log) { line in
                                Text(line.text)
                                    .font(Theme.mono(9.5))
                                    .foregroundStyle(color(line.kind))
                                    .textSelection(.enabled)
                                    .id(line.id)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                    }
                    .onChange(of: store.log.count) { _ in
                        if let last = store.log.last { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
                .frame(width: 520, height: 150)
                .background(Chamfer(cut: 8).fill(Theme.well.opacity(0.95)))
                .overlay(Chamfer(cut: 8).stroke(Theme.line, lineWidth: 1))
            }
            Chip(text: store.showLog ? "▾ REGISTRO USB" : "▸ REGISTRO USB", on: false) { store.showLog.toggle() }
        }
    }

    private func color(_ k: LogLine.Kind) -> Color {
        switch k {
        case .tx: return Theme.dim
        case .ok: return Theme.cyan
        case .save: return Theme.pink
        case .error: return Color(hex: 0xFF6B6B)
        case .info: return Theme.faint
        }
    }
}

/// Software mode: name and manage the active profile.
struct ProfileBar: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(spacing: 8) {
            Text(String(format: "PERFIL %02d/%02d", store.library.active + 1, store.library.count))
                .font(Theme.mono(10, .semibold)).tracking(1.4)
                .foregroundStyle(Theme.pink)
            TextField("Nombre del perfil", text: $store.profileName)
                .textFieldStyle(.plain)
                .font(Theme.display(15))
                .foregroundStyle(Theme.ink)
                .frame(width: 200)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Chamfer(cut: 5).fill(Theme.well))
                .overlay(Chamfer(cut: 5).stroke(Theme.pink.opacity(0.6), lineWidth: 1))
            Chip(text: "DUPLICAR") { store.addProfile(copying: true) }
                .disabled(store.library.count >= ProfileLibrary.maxProfiles)
            Chip(text: "BORRAR") { store.removeProfile() }
                .disabled(store.library.count <= 1)
                .opacity(store.library.count <= 1 ? 0.4 : 1)
            Text("mantén ● la perilla: siguiente perfil")
                .font(Theme.mono(9.5)).foregroundStyle(Theme.faint)
                .padding(.leading, 4)
        }
    }
}
