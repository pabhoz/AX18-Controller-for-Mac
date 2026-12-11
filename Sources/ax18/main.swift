// ax18 — command-line companion of AX18 Control.
//
//   ax18 info                       ask the keyboard for its layout (03 FB FB FB)
//   ax18 dump  <profile.json>       print the reports a write would send (nothing is sent)
//   ax18 write <profile.json> [--layer N]
//   ax18 keys                       list key, media and mouse names for the syntax

import AX18Core
import AX18HID
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func loadProfile(_ path: String) -> Profile {
    guard let data = FileManager.default.contents(atPath: path) else { fail("no puedo leer \(path)") }
    do { return try Profile(json: data) } catch { fail("\(error)") }
}

/// Parses `<command> <profile.json> [--layer N]` strictly: a malformed or unknown option
/// must never fall back to "write every layer".
func profileArgs(_ args: [String], usage: String) -> (path: String, layers: [UInt8]?) {
    var rest = Array(args.dropFirst())
    var layers: [UInt8]?
    if let i = rest.firstIndex(of: "--layer") {
        guard i + 1 < rest.count, let l = UInt8(rest[i + 1]), AX18.layers.contains(l) else {
            fail("--layer necesita 1, 2 o 3")
        }
        layers = [l]
        rest.removeSubrange(i...(i + 1))
    }
    if let bad = rest.first(where: { $0.hasPrefix("-") }) { fail("opción desconocida: \(bad)\n\(usage)") }
    guard rest.count == 1 else { fail(usage) }
    return (rest[0], layers)
}

func printPlan(_ plan: [LayerWrite]) {
    for step in plan {
        print("capa \(step.layer)")
        for (r, label) in zip(step.reports, step.labels) {
            print("  \(Hex.string(r).padding(toLength: 48, withPad: " ", startingAt: 0))  \(label)")
        }
    }
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "info":
    guard let dev = AX18Device.find() else { fail(HIDError.notFound.description) }
    do {
        let reply = try dev.query()
        print(String(format: "AX18 · USB %04X:%04X", AX18.vendorID, dev.productID))
        print("respuesta: \(Hex.string(reply))")
        if let layout = DeviceLayout(reply: reply) { print("\(layout.keys) teclas · \(layout.knobs) perilla(s)") }
    } catch { fail("\(error)") }

case "dump":
    let a = profileArgs(args, usage: "uso: ax18 dump <perfil.json> [--layer N]")
    do { printPlan(try WritePlan.make(loadProfile(a.path), layers: a.layers)) } catch { fail("\(error)") }

case "write":
    let a = profileArgs(args, usage: "uso: ax18 write <perfil.json> [--layer N]")
    let plan: [LayerWrite]
    do { plan = try WritePlan.make(loadProfile(a.path), layers: a.layers) } catch { fail("\(error)") }
    guard !plan.isEmpty else { fail("el perfil no asigna nada") }
    guard let dev = AX18Device.find() else { fail(HIDError.notFound.description) }
    do {
        // write() first checks the layout (3 keys + 1 knob) and refuses anything else.
        try dev.write(plan, progress: { layer, i, n in
            print("capa \(layer) (\(i)/\(n))")
        }, sent: { report, label in
            print("  → \(Hex.string(report).padding(toLength: 48, withPad: " ", startingAt: 0))  \(label)")
        })
        print("listo")
    } catch { fail("\(error)") }

case "keys":
    print("teclas:      " + KeyTable.keys.map(\.name).joined(separator: " "))
    print("modificadores: " + Modifiers.table.map(\.name).joined(separator: " "))
    print("media:       " + MediaTable.items.map { "media:\($0.name)" }.joined(separator: " "))
    print("mouse:       " + MouseAction.allCases.map { "mouse:\($0.syntaxName)" }.joined(separator: " "))
    print("led colores: " + LEDColor.allCases.map(\.syntaxName).joined(separator: " "))
    print("led modos:   " + LEDSetting.modes.map { "\($0)=\(LEDSetting.modeLabel($0))" }.joined(separator: ", "))

default:
    print("""
    uso:
      ax18 info                          consulta el teclado (teclas y perillas)
      ax18 dump  <perfil.json> [--layer N]  muestra los bytes sin enviarlos
      ax18 write <perfil.json> [--layer N]  programa el teclado
      ax18 keys                          nombres válidos para la sintaxis
    """)
}
