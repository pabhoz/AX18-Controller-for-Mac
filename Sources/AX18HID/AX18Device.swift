// IOKit HID transport for the AX18 configuration interface (vendor usage page 0xFF00).
// Mirrors what the vendor app does through hidapi: output reports of 65 bytes,
// report id 0x03 included as the first byte.
//
// Not thread-safe: callers must use one AX18Device from one thread at a time
// (the app funnels all device I/O through a single serial queue).

import AX18Core
import CoreFoundation
import Foundation
import IOKit.hid

public enum HIDError: Error, CustomStringConvertible {
    case notFound
    case openFailed(IOReturn)
    case writeFailed(IOReturn)
    case noReply
    case unsupportedLayout(DeviceLayout)

    public var description: String {
        switch self {
        case .notFound: return "no encuentro el AX18 (USB 514C:8851). ¿Está conectado?"
        case .openFailed(let r): return String(format: "no pude abrir el teclado (IOReturn 0x%08X)", r)
        case .writeFailed(let r): return String(format: "falló el envío al teclado (IOReturn 0x%08X)", r)
        case .noReply: return "el teclado no respondió a la consulta 03 FB FB FB"
        case .unsupportedLayout(let l):
            return "el teclado dice tener \(l.keys) teclas y \(l.knobs) perilla(s); esta herramienta solo conoce el modelo de 3 teclas + 1 perilla, no escribo nada"
        }
    }
}

private func matching() -> CFDictionary {
    [kIOHIDVendorIDKey: AX18.vendorID, kIOHIDPrimaryUsagePageKey: AX18.configUsagePage] as CFDictionary
}

private func intProperty(_ d: IOHIDDevice, _ key: String) -> Int? {
    IOHIDDeviceGetProperty(d, key as CFString) as? Int
}

private func isAX18(_ d: IOHIDDevice) -> Bool {
    guard let pid = intProperty(d, kIOHIDProductIDKey) else { return false }
    return AX18.productIDs.contains(pid)
}

public final class AX18Device {
    private let device: IOHIDDevice
    public let productID: Int
    private var isOpen = false
    /// Lives as long as the device: IOKit may keep the input buffer pointer while it is open.
    private let replyBox = ReplyBox()

    private init(device: IOHIDDevice, productID: Int) {
        self.device = device
        self.productID = productID
    }

    deinit { close() }

    /// Finds the configuration interface of a connected AX18.
    public static func find() -> AX18Device? {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, matching())
        guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return nil }
        for d in set where isAX18(d) {
            return AX18Device(device: d, productID: intProperty(d, kIOHIDProductIDKey) ?? 0)
        }
        return nil
    }

    public func open() throws {
        guard !isOpen else { return }
        let r = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else { throw HIDError.openFailed(r) }
        isOpen = true
    }

    public func close() {
        guard isOpen else { return }
        IOHIDDeviceRegisterInputReportCallback(device, replyBox.buffer, ReplyBox.capacity, nil, nil)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        isOpen = false
    }

    public func send(_ report: [UInt8]) throws {
        try open()
        let r = report.withUnsafeBufferPointer {
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(report[0]), $0.baseAddress!, report.count)
        }
        guard r == kIOReturnSuccess else { throw HIDError.writeFailed(r) }
    }

    /// Sends `03 FB FB FB` and waits, on the calling thread's run loop, for a reply that
    /// starts with `03 FB`. Other input reports are ignored.
    public func query(timeout: TimeInterval = 1.0) throws -> [UInt8] {
        try open()
        guard let runLoop = CFRunLoopGetCurrent() else { throw HIDError.noReply }
        let box = replyBox
        box.reply = nil
        let ctx = Unmanaged.passUnretained(box).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(device, box.buffer, ReplyBox.capacity, { context, _, _, _, _, report, length in
            guard let context else { return }
            let box = Unmanaged<ReplyBox>.fromOpaque(context).takeUnretainedValue()
            let data = Array(UnsafeBufferPointer(start: report, count: length))
            if box.reply == nil, DeviceLayout.isQueryReply(data) { box.reply = data }
        }, ctx)
        IOHIDDeviceScheduleWithRunLoop(device, runLoop, CFRunLoopMode.defaultMode.rawValue)
        defer {
            IOHIDDeviceUnscheduleFromRunLoop(device, runLoop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceRegisterInputReportCallback(device, box.buffer, ReplyBox.capacity, nil, nil)
        }
        try send(Report.query())
        let deadline = Date().addingTimeInterval(timeout)
        while box.reply == nil, Date() < deadline {
            CFRunLoopRunInMode(CFRunLoopMode.defaultMode, 0.02, true)
        }
        guard let reply = box.reply else { throw HIDError.noReply }
        return reply
    }

    /// Asks the device for its layout and refuses anything but 3 keys + 1 knob.
    @discardableResult
    public func verifyLayout() throws -> DeviceLayout {
        let reply = try query()
        guard let layout = DeviceLayout(reply: reply) else { throw HIDError.noReply }
        guard layout.isSupported else { throw HIDError.unsupportedLayout(layout) }
        return layout
    }

    /// Verifies the layout, then writes the plan layer by layer, pausing after each save as
    /// the vendor app does. `sent` is called after each report is accepted by IOKit.
    public func write(
        _ plan: [LayerWrite],
        progress: (_ layer: UInt8, _ index: Int, _ total: Int) -> Void = { _, _, _ in },
        sent: (_ report: [UInt8], _ label: String) -> Void = { _, _ in }
    ) throws {
        try verifyLayout()
        for (i, step) in plan.enumerated() {
            progress(step.layer, i + 1, plan.count)
            for (report, label) in zip(step.reports, step.labels) {
                try send(report)
                sent(report, label)
                Thread.sleep(forTimeInterval: 0.01)
            }
            Thread.sleep(forTimeInterval: AX18.saveDelay)
        }
    }
}

private final class ReplyBox {
    static let capacity = 128
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
    var reply: [UInt8]?
    deinit { buffer.deallocate() }
}

/// Reports plug/unplug of the AX18 on the main run loop. Keep it alive while in use.
public final class DeviceWatcher {
    private let manager: IOHIDManager
    private var count = 0
    private let onChange: (Bool) -> Void

    public init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, matching())
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            guard let context, isAX18(device) else { return }
            let me = Unmanaged<DeviceWatcher>.fromOpaque(context).takeUnretainedValue()
            me.count += 1
            me.onChange(true)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context, isAX18(device) else { return }
            let me = Unmanaged<DeviceWatcher>.fromOpaque(context).takeUnretainedValue()
            me.count = max(0, me.count - 1)
            me.onChange(me.count > 0)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    }

    deinit {
        IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    }
}
