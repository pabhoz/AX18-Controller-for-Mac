// Runtime of software mode: global hot keys for the bridge keys, the performer that
// reproduces actions with CGEvent, and the on-screen profile HUD.

import AppKit
import ApplicationServices
import AX18Core
import Carbon.HIToolbox
import SwiftUI

// MARK: - Global hot keys

/// Registers the bridge keys (F13, F16–F20) as system-wide hot keys. Carbon hot keys need
/// no permission and swallow the key, so other apps never see it.
final class HotKeys {
    /// (control, pressed?, event time in seconds since boot). Called on the main thread.
    var onEvent: ((PhysicalKey, Bool, TimeInterval) -> Void)?

    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x4158_3138  // "AX18"

    /// Returns the controls whose key could not be registered (another app owns it).
    @discardableResult
    func register() -> [PhysicalKey] {
        unregister()
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let me = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, user in
            guard let event, let user else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == HotKeys.signature,
                  let key = PhysicalKey.allCases.first(where: { UInt32($0.rawValue) == id.id }) else {
                return OSStatus(eventNotHandledErr)
            }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let time = GetEventTime(event)
            Unmanaged<HotKeys>.fromOpaque(user).takeUnretainedValue().onEvent?(key, pressed, time)
            return noErr
        }, specs.count, &specs, me, &handler)
        guard installed == noErr else { return Bridge.triggers.map(\.key) }

        var failed: [PhysicalKey] = []
        for t in Bridge.triggers {
            guard let code = Bridge.macKeyCode(for: t.key) else { failed.append(t.key); continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(t.key.rawValue))
            let status = RegisterEventHotKey(UInt32(code), 0, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref) } else { failed.append(t.key) }
        }
        return failed
    }

    func unregister() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    deinit { unregister() }
}

// MARK: - Performer

/// Reproduces an action as if the keyboard had sent it. Posting events needs the
/// Accessibility permission (System Settings › Privacy & Security › Accessibility).
enum Performer {
    static func isTrusted(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Opening an app needs no permission; posting keyboard, media or mouse events does.
    static func needsAccessibility(_ action: Action) -> Bool {
        if case .media(let u) = action, case .openApp = SoftMedia.of(u) { return false }
        return true
    }

    /// Keyboard events go through this queue so long macros never block the UI.
    private static let queue = DispatchQueue(label: "ax18.perform", qos: .userInteractive)

    /// Performs `action`; returns a message when (part of) it cannot be reproduced on the Mac.
    @MainActor
    static func perform(_ action: Action) -> String? {
        switch action {
        case .keys(let steps):
            if steps.contains(where: Bridge.isTrigger) {
                return "F13 y F16–F20 sin modificadores son las teclas del modo perfiles; no se pueden enviar"
            }
            let missing = steps.filter { $0.key != 0 && MacKeyCode.fromUsage[$0.key] == nil }
            if !missing.isEmpty { return "esa tecla no existe en el Mac: \(missing.map(ActionLabel.stroke).joined(separator: ", "))" }
            queue.async {
                for (i, s) in steps.enumerated() {
                    if i > 0 { usleep(12_000) }
                    postStroke(s)
                }
            }
            return nil
        case .media(let usage):
            switch SoftMedia.of(usage) {
            case .systemKey(let k):
                postSystemKey(k)
                return nil
            case .shortcut(let s):
                queue.async { postStroke(s) }
                return nil
            case .openApp(let bundle):
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return "no encontré la app \(bundle)" }
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                return nil
            case .unsupported:
                return "esa tecla multimedia no tiene equivalente en el Mac en modo perfiles"
            }
        case .mouse(let m):
            queue.async { postMouse(m) }
            return nil
        }
    }

    private static func flags(_ m: Modifiers) -> CGEventFlags {
        var f: CGEventFlags = []
        if m.contains(.ctrl) || m.contains(.rightCtrl) { f.insert(.maskControl) }
        if m.contains(.alt) || m.contains(.rightAlt) { f.insert(.maskAlternate) }
        if m.contains(.shift) || m.contains(.rightShift) { f.insert(.maskShift) }
        if m.contains(.cmd) || m.contains(.rightCmd) { f.insert(.maskCommand) }
        return f
    }

    /// Presses the modifiers, taps the key, releases the modifiers (system shortcuts such as
    /// ⌘⇧4 only react to real modifier key events, not just to flags on the key event).
    private static func postStroke(_ s: KeyStroke) {
        let src = CGEventSource(stateID: .hidSystemState)
        let mods = MacKeyCode.modifierKeys.filter { s.modifiers.contains($0.flag) }
        var held: Modifiers = []
        for m in mods {
            held.insert(m.flag)
            let e = CGEvent(keyboardEventSource: src, virtualKey: m.code, keyDown: true)
            e?.flags = flags(held)
            e?.post(tap: .cghidEventTap)
        }
        if s.key != 0, let code = MacKeyCode.fromUsage[s.key] {
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
                e?.flags = flags(s.modifiers)
                e?.post(tap: .cghidEventTap)
            }
        }
        for m in mods.reversed() {
            held.remove(m.flag)
            let e = CGEvent(keyboardEventSource: src, virtualKey: m.code, keyDown: false)
            e?.flags = flags(held)
            e?.post(tap: .cghidEventTap)
        }
    }

    /// Media keys are "system defined" events (subtype 8) carrying an NX_KEYTYPE.
    private static func postSystemKey(_ key: Int32) {
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: Int((key << 16) | Int32(state << 8)), data2: -1
            )
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    private static func postMouse(_ m: MouseAction) {
        let src = CGEventSource(stateID: .hidSystemState)
        let at = CGEvent(source: nil)?.location ?? .zero
        func click(_ down: CGEventType, _ up: CGEventType, _ button: CGMouseButton) {
            CGEvent(mouseEventSource: src, mouseType: down, mouseCursorPosition: at, mouseButton: button)?.post(tap: .cghidEventTap)
            CGEvent(mouseEventSource: src, mouseType: up, mouseCursorPosition: at, mouseButton: button)?.post(tap: .cghidEventTap)
        }
        func scroll(_ lines: Int32, _ mods: Modifiers) {
            let e = CGEvent(scrollWheelEvent2Source: src, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)
            e?.flags = flags(mods)
            e?.post(tap: .cghidEventTap)
        }
        switch m {
        case .leftClick: click(.leftMouseDown, .leftMouseUp, .left)
        case .rightClick: click(.rightMouseDown, .rightMouseUp, .right)
        case .middleClick: click(.otherMouseDown, .otherMouseUp, .center)
        case .wheelUp: scroll(1, [])
        case .wheelDown: scroll(-1, [])
        case .ctrlWheelUp: scroll(1, .ctrl)
        case .ctrlWheelDown: scroll(-1, .ctrl)
        case .shiftWheelUp: scroll(1, .shift)
        case .shiftWheelDown: scroll(-1, .shift)
        case .altWheelUp: scroll(1, .alt)
        case .altWheelDown: scroll(-1, .alt)
        }
    }
}

// MARK: - HUD

/// Borderless, click-through panel near the bottom of the screen, like the volume HUD.
@MainActor
final class ProfileHUD {
    private var panel: NSPanel?
    private var hide: DispatchWorkItem?
    private var generation = 0

    func show(title: String, subtitle: String, warning: Bool = false) {
        let size = NSSize(width: 340, height: 92)
        let panel = self.panel ?? makePanel(size)
        self.panel = panel
        panel.contentView = NSHostingView(rootView: HUDView(title: title, subtitle: subtitle, warning: warning))
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.minY + 110))
        }
        generation += 1
        let shown = generation
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        hide?.cancel()
        let work = DispatchWorkItem { [weak self, weak panel] in
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.35
                panel?.animator().alphaValue = 0
            }, completionHandler: {
                // A newer show() may have started during the fade: leave it on screen.
                Task { @MainActor in
                    if self?.generation == shown { panel?.orderOut(nil) }
                }
            })
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }

    private func makePanel(_ size: NSSize) -> NSPanel {
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return p
    }
}

private struct HUDView: View {
    let title: String
    let subtitle: String
    let warning: Bool

    var body: some View {
        let accent = warning ? Theme.pink : Theme.cyan
        VStack(spacing: 6) {
            Text(subtitle.uppercased())
                .font(Theme.mono(10, .semibold)).tracking(2)
                .foregroundStyle(accent)
            Text(title)
                .font(Theme.display(24))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 22)
        .frame(width: 340, height: 92)
        .background(Chamfer(cut: 12).fill(Theme.bg2.opacity(0.94)))
        .overlay(Chamfer(cut: 12).stroke(accent, lineWidth: 1))
        .shadow(color: accent.opacity(0.5), radius: 12)
        .preferredColorScheme(.dark)
    }
}
