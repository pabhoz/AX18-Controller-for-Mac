// Self-checks for AX18Core. Run: swift run ax18-checks
// Expected bytes come from the vendor app's disassembly (see docs/PROTOCOL.md).

import AX18Core
import Foundation

var failures = 0
var passed = 0

func check(_ cond: @autoclosure () throws -> Bool, _ name: String, file: StaticString = #file, line: UInt = #line) {
    do {
        if try cond() { passed += 1; return }
        print("FAIL \(name) (line \(line))")
    } catch {
        print("FAIL \(name): threw \(error) (line \(line))")
    }
    failures += 1
}

func throwsError(_ body: () throws -> Void) -> Bool {
    do { try body(); return false } catch { return true }
}

func prefix(_ r: [UInt8], _ n: Int) -> [UInt8] { Array(r.prefix(n)) }

// --- Report bytes ---
check(Report.query() == [0x03, 0xFB, 0xFB, 0xFB] + Array(repeating: 0, count: 61), "query report")
check(Report.save() == [0x03, 0xFD, 0xFE, 0xFF] + Array(repeating: 0, count: 61), "save report")
check(Report.query().count == 65, "reports are 65 bytes")

let cmdC = try Report.binding(.key1, layer: 1, action: .keys([KeyStroke(modifiers: .cmd, key: 0x06)]))
check(prefix(cmdC, 13) == [0x03, 0xFD, 0x01, 0x01, 0x01, 0, 0, 0, 0, 0, 0x01, 0x08, 0x06], "cmd+c on key1 layer1")
check(cmdC.count == 65 && cmdC[13...].allSatisfy { $0 == 0 }, "binding is zero padded")

let macro = try Report.binding(.knobRight, layer: 3, action: .keys([
    KeyStroke(key: 0x0B), KeyStroke(modifiers: .shift, key: 0x12),
]))
check(prefix(macro, 15) == [0x03, 0xFD, 0x12, 0x03, 0x01, 0, 0, 0, 0, 0, 0x02, 0x00, 0x0B, 0x02, 0x12], "two-step macro on knob right layer 3")

let vol = try Report.binding(.knobLeft, layer: 2, action: .media(0x00EA))
check(prefix(vol, 13) == [0x03, 0xFD, 0x10, 0x02, 0x02, 0, 0, 0, 0, 0, 0x02, 0xEA, 0x00], "media voldown: count 2, little endian")
let calc = try Report.binding(.key3, layer: 1, action: .media(0x0192))
check(calc[11] == 0x92 && calc[12] == 0x01, "media 16-bit usage little endian")

let click = try Report.binding(.knobPress, layer: 1, action: .mouse(.rightClick))
check(prefix(click, 16) == [0x03, 0xFD, 0x11, 0x01, 0x03, 0, 0, 0, 0, 0, 0x01, 0x00, 0x02, 0, 0, 0], "mouse right click")
let wheel = try Report.binding(.knobLeft, layer: 1, action: .mouse(.ctrlWheelDown))
check(wheel[11] == 0x01 && wheel[12] == 0 && wheel[15] == 0xFF, "ctrl + wheel down: mod 1, wheel 0xFF at rec[14]")

let led = try Report.led(LEDSetting(mode: 2, color: .blue), layer: 1)
check(prefix(led, 13) == [0x03, 0xFE, 0xB0, 0x01, 0x08, 0, 0, 0, 0, 0, 0x01, 0x00, 0x62], "LED mode 2 blue")

check(throwsError { _ = try Report.binding(.key1, layer: 4, action: .media(0xE9)) }, "layer 4 rejected")
check(throwsError { _ = try Report.binding(.key1, layer: 1, action: .keys([])) }, "empty macro rejected")
check(throwsError { _ = try Report.binding(.key1, layer: 1, action: .keys(Array(repeating: KeyStroke(key: 4), count: 21))) }, "21 steps rejected")
check((try? Report.binding(.key1, layer: 1, action: .keys(Array(repeating: KeyStroke(key: 4), count: 20)))) != nil, "20 steps accepted")
check(throwsError { _ = try Report.led(LEDSetting(mode: 6, color: .red), layer: 1) }, "LED mode 6 rejected")

// --- Syntax ---
check(try ActionSyntax.parse("cmd+c") == .keys([KeyStroke(modifiers: .cmd, key: 0x06)]), "parse cmd+c")
check(try ActionSyntax.parse("Cmd + Shift + 4") == .keys([KeyStroke(modifiers: [.cmd, .shift], key: 0x21)]), "parse spaced, mixed case")
check(try ActionSyntax.parse("shift") == .keys([KeyStroke(modifiers: .shift, key: 0)]), "modifier alone")
check(try ActionSyntax.parse("cmd+-") == .keys([KeyStroke(modifiers: .cmd, key: 0x2D)]), "cmd+-")
check(try ActionSyntax.parse("f13") == .keys([KeyStroke(key: 0x68)]), "f13")
check(try ActionSyntax.parse("media:volup") == .media(0x00E9), "media:volup")
check(try ActionSyntax.parse("media:0x00e2") == .media(0x00E2), "media hex")
check(try ActionSyntax.parse("mouse:alt+wheelup") == .mouse(.altWheelUp), "mouse alt+wheelup")
check(throwsError { _ = try ActionSyntax.parse("cmd+nope") }, "unknown key rejected")
check(throwsError { _ = try ActionSyntax.parse("c+cmd") }, "key before modifier rejected")
check(throwsError { _ = try ActionSyntax.parse("media:warp") }, "unknown media rejected")
for s in ["cmd+c", "ctrl+alt+shift+cmd+f19", "media:playpause", "mouse:middle", "shift", "enter"] {
    check(try ActionSyntax.format(ActionSyntax.parse(s)) == [s], "round trip \(s)")
}
check(ActionLabel.long(try ActionSyntax.parse("cmd+shift+4")) == "⇧⌘ + 4", "label combo")
check(ActionLabel.short(try ActionSyntax.parse("cmd+c")) == "⌘C", "short label")

// --- Profile JSON + plan ---
let json = """
{"layers":[
  {"led":{"mode":2,"color":"blue"},"keys":{"key1":"cmd+c","key3":["cmd+space","t","enter"],"knob_right":"media:volup"}},
  {"keys":{"knob_press":"mouse:left"}},
  {}
]}
"""
let profile = try Profile(json: Data(json.utf8))
check(profile[1].bindings.count == 3 && profile[1].led == LEDSetting(mode: 2, color: .blue), "profile layer 1 parsed")
check(profile[2].bindings[.knobPress] == .mouse(.leftClick), "profile layer 2 parsed")
check(try Profile(json: profile.jsonData()) == profile, "profile JSON round trip")
check(throwsError { _ = try Profile(json: Data(#"{"layers":[{"keys":{"key9":"a"}}]}"#.utf8)) }, "unknown control rejected")

let plan = try WritePlan.make(profile)
check(plan.map(\.layer) == [1, 2], "plan skips empty layers")
check(plan[0].reports.count == 5, "layer 1: LED + 3 bindings + save")
check(plan[0].reports.first?[1] == 0xFE && plan[0].reports.last == Report.save(), "LED first, save last")
check(plan[0].reports[1...3].map { $0[2] } == [0x01, 0x03, 0x12], "bindings sorted by key id")

check(Profile.starter.changeCount(since: Profile.starter) == 0, "no changes against itself")
var edited = Profile.starter
edited[1].bindings[.key1] = .media(0xE2)
edited[2].led = LEDSetting(mode: 0, color: .red)
check(edited.changeCount(since: Profile.starter) == 2, "change count")

// --- Regressions from the adversarial review ---
// Keypad names must survive the "+" separator; raw usages must round-trip.
check(try ActionSyntax.parse("cmd+kpplus") == .keys([KeyStroke(modifiers: .cmd, key: 0x57)]), "cmd+kpplus")
for s in ["cmd+kpplus", "kpminus", "kpdot", "0x87", "shift+0x87"] {
    check(try ActionSyntax.format(ActionSyntax.parse(s)) == [s], "round trip \(s)")
}
check(throwsError { _ = try ActionSyntax.parse("cmd++") }, "cmd++ rejected")
check(throwsError { _ = try ActionSyntax.parse("0x00") }, "usage 0 rejected")
// Empty steps never reach the device.
check(throwsError { _ = try Report.binding(.key1, layer: 1, action: .keys([KeyStroke(modifiers: .cmd, key: 6), KeyStroke(key: 0)])) }, "empty step rejected")
// Consumer range of the device's report descriptor.
check(throwsError { _ = try ActionSyntax.parse("media:0x0000") }, "media 0 rejected")
check(throwsError { _ = try ActionSyntax.parse("media:0x0300") }, "media above 0x2FF rejected")
check(throwsError { _ = try Report.binding(.key1, layer: 1, action: .media(0)) }, "report media 0 rejected")
check(try ActionSyntax.parse("media: volup") == .media(0xE9), "media with space")
check(try ActionSyntax.parse("mouse: ctrl + wheelup") == .mouse(.ctrlWheelUp), "mouse with spaces")
// A missing slot means "leave the keyboard as it is": not a pending change, nothing sent.
var removed = Profile.starter
removed[1].bindings[.key1] = nil
check(removed.changeCount(since: Profile.starter) == 0, "removal is not a pending change")
check(removed.layersToWrite(since: Profile.starter).isEmpty, "removal writes nothing")
check(Profile().changeCount(since: Profile.starter) == 0, "empty profile has nothing pending")
var changed = Profile.starter
changed[1].bindings[.key2] = .media(0xE2)
check(changed.layersToWrite(since: Profile.starter) == [1], "only the changed layer is written")
let afterWrite = (nil as Profile?).map { $0 } ?? Profile()
let recorded = afterWrite.recordingWrite(of: Profile.starter, layers: [1])
check(Profile.starter.changeCount(since: recorded) == 0, "recordingWrite clears pending slots")
check(removed.changeCount(since: recorded) == 0, "written keeps slots the profile no longer sends")
check(Profile.starter.layersToWrite(since: nil) == [1], "unknown device state: write assigned layers")
// Query reply validation.
check(DeviceLayout(reply: [0x03, 0xFB, 0x03, 0x01])?.isSupported == true, "3+1 supported")
check(DeviceLayout(reply: [0x03, 0xFB, 0x04, 0x01])?.isSupported == false, "4+1 not supported")
check(DeviceLayout(reply: [0x03, 0xFC, 0x03, 0x01]) == nil, "non-FB reply ignored")
check(DeviceLayout(reply: [0x01, 0x00, 0x00, 0x00]) == nil, "keyboard report ignored")
check(AX18.productIDs == [0x8851], "only the verified PID")
// The first-run profile must not touch the LED (a default mode switched off the key lights).
check(Profile.starter.layers.allSatisfy { $0.led == nil }, "starter leaves the LED alone")
// Persistence guard.
check(Profile.starter.roundTrips, "starter round-trips")
check(profile.roundTrips, "parsed profile round-trips")

// --- Software profiles ---
// Bridge: unique function keys on all three layers, F14/F15 avoided (display brightness).
let bridge = Bridge.profile(led: LEDSetting(mode: 4, color: .cyan))
check(bridge.nonEmptyLayers == [1, 2, 3], "bridge covers every hardware layer")
check(Set(Bridge.triggers.map(\.usage)).count == PhysicalKey.allCases.count, "one distinct trigger per control")
check(!Bridge.triggers.contains { $0.usage == 0x69 || $0.usage == 0x6A }, "bridge avoids F14/F15")
check(PhysicalKey.allCases.allSatisfy { Bridge.macKeyCode(for: $0) != nil }, "every trigger has a macOS key code")
check(PhysicalKey.allCases.allSatisfy { Bridge.key(forMacKeyCode: Bridge.macKeyCode(for: $0)!) == $0 }, "trigger key codes map back")
check(bridge[2].bindings[.knobPress] == .keys([KeyStroke(key: 0x6E)]), "knob press sends F19")
check(bridge[3].led == LEDSetting(mode: 4, color: .cyan), "bridge carries the LED")
check(MacKeyCode.fromUsage[0x21] == 21, "usage → mac key code (4)")
// Library: migration, cycling, add/remove limits, JSON round trip.
var lib = ProfileLibrary(from: Profile.starter)
check(lib.count == 1 && lib.currentName == "Capa 1", "library from starter: one profile per used layer")
check(lib.current.bindings == Profile.starter[1].bindings, "migrated bindings kept")
check(ProfileLibrary(from: Profile()).currentName == "Perfil 1", "empty profile gives one blank profile")
lib.add(copyingCurrent: true)
check(lib.count == 2 && lib.active == 1 && lib.current.bindings == Profile.starter[1].bindings, "duplicate inserts after and selects")
lib.add(copyingCurrent: false)
check(lib.active == 2 && lib.current.bindings.isEmpty, "new profile is empty")
lib.rename("   ")
check(lib.currentName == "Perfil 3", "blank name falls back to position")
lib.rename(String(repeating: "x", count: 40))
check(lib.current.name.count == ProfileLibrary.maxNameLength, "names are capped")
lib.next()
check(lib.active == 0, "next wraps around")
lib.rename("Música")
lib.enabled = true
lib.led = LEDSetting(mode: 3, color: .blue)
check(lib.roundTrips, "library round-trips")
check(try ProfileLibrary(json: lib.jsonData()) == lib, "library JSON keeps everything")
check(ProfileLibrary.looksLikeLibrary(try lib.jsonData()), "library JSON detected")
check(!ProfileLibrary.looksLikeLibrary(try Profile.starter.jsonData()), "layer profile not taken for a library")
check(throwsError { _ = try ProfileLibrary(json: Data(#"{"profiles":[{"name":"x","keys":{"key1":"kp+"}}]}"#.utf8)) }, "bad action in library rejected")
check(ProfileLibrary(profiles: [], active: 9).active == 0, "library never empty, index clamped")
var one = ProfileLibrary()
check(!one.removeCurrent() && one.count == 1, "last profile cannot be removed")
var full = ProfileLibrary()
for _ in 0..<20 { full.add(copyingCurrent: false) }
check(full.count == ProfileLibrary.maxProfiles, "profile count capped")
// Hold gesture: tap vs hold, repeat ignored, the release after a hold is swallowed.
var g = HoldGesture(threshold: 0.6)
check(g.down(at: 10), "press starts")
check(!g.down(at: 10.1), "auto-repeat ignored")
check(g.timerFired(at: 10.3) == .none, "no hold before threshold")
check(g.up(at: 10.2) == .tap, "short press is a tap")
g.down(at: 20)
check(g.timerFired(at: 20.61) == .hold, "hold reported by the timer")
check(g.timerFired(at: 20.9) == .none, "hold reported once")
check(g.up(at: 21) == .none, "release after hold swallowed")
g.down(at: 30)
check(g.up(at: 30.7) == .hold, "late timer: release reports the hold")
check(g.up(at: 31) == .none, "stray release ignored")
g.down(at: 40)
check(!g.down(at: 42), "repeat within a few seconds still ignored")
check(g.down(at: 50), "lost release: a much later press starts over")
check(g.up(at: 50.1) == .tap, "and works as a tap")
// Bridge keys as actions would loop through their own hot key.
check(Bridge.containsTrigger(try ActionSyntax.parse("f13")), "bare F13 is a trigger")
check(!Bridge.containsTrigger(try ActionSyntax.parse("cmd+f13")), "F13 with a modifier is not")
check(!Bridge.containsTrigger(try ActionSyntax.parse("f14")), "F14 is not a trigger")
var afterBridge = Profile.starter
let leftover = Bridge.leftovers(in: afterBridge, written: Bridge.profile(led: nil))
check(leftover.count == 12 && !leftover.contains { $0.layer == 1 }, "unassigned slots keep bridge keys")
afterBridge[2] = Profile.starter[1]
check(Bridge.leftovers(in: afterBridge, written: Bridge.profile(led: nil)).count == 6, "assigning a layer clears its leftovers")
check(Bridge.leftovers(in: afterBridge, written: nil).isEmpty, "unknown device state: no leftovers claimed")
// Media reproduced on the Mac.
check(SoftMedia.of(0x00E9) == .systemKey(0) && SoftMedia.of(0x00CD) == .systemKey(16), "volume/play use system keys")
check(SoftMedia.of(0x0192) == .openApp("com.apple.calculator"), "calculator opens the app")
check(SoftMedia.of(0x0001) == .unsupported, "unknown consumer usage unsupported")
check(MediaTable.items.filter { SoftMedia.of($0.usage) == .unsupported }.map(\.name) == ["stop"], "only stop lacks a Mac equivalent")

print("\(passed) checks passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
