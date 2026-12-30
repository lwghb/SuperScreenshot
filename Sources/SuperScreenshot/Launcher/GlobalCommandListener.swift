import AppKit

/// A single listener owns gesture recognition in both foreground and background.
/// Its event-tap callback never performs UI work or depends on NSApp.isActive.
final class GlobalCommandListener: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled: Bool
    private var stopped = false
    private var loop: CFRunLoop?
    private var listening = false
    private var authorized = false
    private var hasPublished = false
    private let permissionCheck: () -> Bool
    private var thread: Thread?
    // The following fields belong only to the listener thread.
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var timer: CFRunLoopTimer?
    private var gesture: CommandEventState
    private let onTrigger: () -> Void
    private let onStatus: (Bool, Bool) -> Void
    var isListening: Bool { lock.lock(); defer { lock.unlock() }; return listening }
    init(enabled: Bool, interval: Double, permissionCheck: @escaping () -> Bool = CGPreflightListenEventAccess, onTrigger: @escaping () -> Void, onStatus: @escaping (Bool, Bool) -> Void) {
        self.enabled = enabled; self.permissionCheck = permissionCheck; self.gesture = CommandEventState(maxHold: 0.4, interval: max(0.35, min(interval, 0.7))); self.onTrigger = onTrigger; self.onStatus = onStatus
    }
    func start() {
        guard thread == nil else { return }
        let worker = Thread { [weak self] in self?.run() }; worker.name = "SuperScreenshot.command-listener"; worker.qualityOfService = .userInteractive; thread = worker; worker.start()
    }
    private func schedule(_ operation: @escaping () -> Void) {
        lock.lock(); let current = loop; lock.unlock()
        guard let current else { return }; CFRunLoopPerformBlock(current, CFRunLoopMode.commonModes.rawValue, operation); CFRunLoopWakeUp(current)
    }
    func setEnabled(_ value: Bool) { lock.lock(); enabled = value; lock.unlock(); schedule { [weak self] in self?.gesture.cancel(); self?.repair() } }
    func refresh() { schedule { [weak self] in self?.gesture.cancel(); self?.repair() } }
    func reset() { schedule { [weak self] in self?.gesture.cancel() } }
    func stop() { lock.lock(); stopped = true; let current = loop; lock.unlock(); if let current { CFRunLoopStop(current); CFRunLoopWakeUp(current) } }
    /// Local events are fallback-only. The tap and the fallback cannot recognize the same stream twice.
    func observeLocal(_ event: NSEvent) {
        let type = event.type, code: UInt16 = event.type == .flagsChanged ? event.keyCode : 0, flags = event.modifierFlags, time = event.timestamp
        schedule { [weak self] in
            guard let self else { return }
            self.consume(origin: .local, flagsChanged: type == .flagsChanged, keyCode: code, command: flags.contains(.command), other: !flags.intersection([.shift, .control, .option, .function]).isEmpty, time: time)
        }
    }
    private func run() {
        let current = CFRunLoopGetCurrent()!
        lock.lock(); loop = current; let alreadyStopped = stopped; lock.unlock()
        guard !alreadyStopped else { return }
        timer = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + 3, 3, 0, 0) { [weak self] _ in self?.repair() }
        if let timer { CFRunLoopAddTimer(current, timer, .commonModes) }
        repair(); CFRunLoopRun()
        releaseTap(); if let timer { CFRunLoopTimerInvalidate(timer) }
        lock.lock(); loop = nil; listening = false; lock.unlock()
    }
    private func releaseTap() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil; tap = nil; gesture.cancel()
    }
    private func publish(permission: Bool, active: Bool) {
        lock.lock(); let changed = !hasPublished || authorized != permission || listening != active; hasPublished = true; authorized = permission; listening = active; lock.unlock()
        if changed { DispatchQueue.main.async { [weak self] in self?.onStatus(permission, active) } }
    }
    private func repair() {
        lock.lock(); let shouldListen = enabled && !stopped; lock.unlock()
        let permission = permissionCheck()
        guard shouldListen && permission else { if tap != nil || source != nil { releaseTap() } else if !shouldListen { gesture.cancel() }; publish(permission: permission, active: false); return }
        if let tap, !CFMachPortIsValid(tap) { releaseTap() }
        if tap == nil {
            let events: [CGEventType] = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown]
            let mask = events.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
            tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let owner = Unmanaged<GlobalCommandListener>.fromOpaque(context).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { owner.gesture.cancel(); owner.repair() }
                else { owner.consume(flagsChanged: type == .flagsChanged, keyCode: type == .flagsChanged ? UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)) : 0, command: event.flags.contains(.maskCommand), other: !event.flags.intersection([.maskShift, .maskControl, .maskAlternate, .maskSecondaryFn]).isEmpty, time: Double(event.timestamp) / 1_000_000_000) }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
            if let tap { source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0); if let source { CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes) } }
        }
        if let tap, !CGEvent.tapIsEnabled(tap: tap) { gesture.cancel(); CGEvent.tapEnable(tap: tap, enable: true) }
        publish(permission: permission, active: tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false)
    }
    private func consume(origin: CommandEventState.Origin = .global, flagsChanged: Bool, keyCode: UInt16, command: Bool, other: Bool, time: Double) {
        lock.lock(); let active = enabled && !stopped; lock.unlock()
        guard active else { gesture.cancel(); return }
        if gesture.update(origin: origin, globalListening: tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false, flagsChanged: flagsChanged, keyCode: keyCode, command: command, otherModifier: other, time: time) {
            // Release the event callback immediately; opening/closing the panel may be expensive.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }; self.lock.lock(); let active = self.enabled && !self.stopped; self.lock.unlock(); if active { self.onTrigger() }
            }
        }
    }
}
