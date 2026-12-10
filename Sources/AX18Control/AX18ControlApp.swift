import AppKit
import AX18Core
import SwiftUI

@main
struct AX18ControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup("AX18 Controller") {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .saveItem) {
                Button("Importar perfil…") { store.importProfile() }.keyboardShortcut("o")
                Button("Exportar perfil…") { store.exportProfile() }.keyboardShortcut("e")
                Divider()
                Button("Escribir al teclado") { store.write() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!store.canWrite)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched with `swift run` (no app bundle).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct ContentView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(spacing: 0) {
            ChromeBar()
            HStack(spacing: 0) {
                LayerRail()
                Stage()
            }
        }
        .frame(width: 1120)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.bg)
        .overlay(ScanLines())
        .ignoresSafeArea()
        // The hidden title bar (28 pt) is reclaimed by ignoresSafeArea: 672 + 28 = 700 visible.
        .frame(width: 1120, height: 672)
    }
}

struct ChromeBar: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(spacing: 14) {
            Color.clear.frame(width: 64, height: 1)  // room for the window's traffic lights
            (Text("AX18").foregroundColor(Theme.ink) + Text("://").foregroundColor(Theme.pink) + Text("CONTROL").foregroundColor(Theme.ink))
                .font(Theme.display(14))
                .tracking(3)
            Spacer()
            status
            Chip(text: "MODO PRUEBA", on: store.dryRun, accent: Theme.yellow) { store.dryRun.toggle() }
                .help("Muestra los bytes en el registro sin enviarlos al teclado")
            Chip(text: "IMPORTAR") { store.importProfile() }
            Chip(text: "EXPORTAR") { store.exportProfile() }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(Theme.bg2)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private var status: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(store.connected ? Theme.cyan : Theme.pink.opacity(0.6))
                .frame(width: 8, height: 8)
                .shadow(color: store.connected ? Theme.cyan : .clear, radius: 5)
            Group {
                if store.connected {
                    Text("ENLAZADO")
                    sep
                    Text(String(format: "514C:%04X", store.productID ?? 0x8851))
                    if let l = store.layout {
                        sep
                        Text("\(l.keys) TECLAS · \(l.knobs) PERILLA")
                    }
                } else {
                    Text("SIN TECLADO · CONECTA EL AX18")
                }
            }
            .font(Theme.mono(10.5))
            .tracking(0.8)
            .foregroundStyle(Theme.dim)
        }
    }

    private var sep: some View { Text("/").foregroundStyle(Theme.faint) }
}

struct LayerRail: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(spacing: 10) {
            ForEach(AX18.layers, id: \.self) { l in
                RailButton(top: "CAPA", main: String(format: "%02d", l), on: store.layer == l, accent: Theme.cyan) {
                    store.selectLayer(l)
                }
            }
            Spacer()
            RailButton(top: "LED", main: "◐", on: store.selection == .led, accent: Theme.green) {
                store.select(store.selection == .led ? .control(.key1) : .led)
            }
            .help("Luz del teclado para esta capa")
        }
        .padding(.vertical, 22)
        .frame(width: 90)
        .background(Theme.bg.opacity(0.85))
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.line).frame(width: 1) }
    }
}

struct RailButton: View {
    let top: String
    let main: String
    let on: Bool
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(top).font(Theme.mono(7.5)).tracking(1.4)
                    .foregroundStyle(on ? Theme.bg : Theme.faint)
                Text(main).font(Theme.display(17))
                    .foregroundStyle(on ? Theme.bg : accent == Theme.green ? Theme.green : Theme.dim)
            }
            .frame(width: 54, height: 54)
            .background(Chamfer(cut: 7).fill(on ? accent : Theme.bg2))
            .overlay(Chamfer(cut: 7).stroke(on ? accent : Theme.line, lineWidth: 1))
            .shadow(color: on ? accent.opacity(0.5) : .clear, radius: 9)
            .contentShape(Chamfer(cut: 7))
        }
        .buttonStyle(.plain)
    }
}
