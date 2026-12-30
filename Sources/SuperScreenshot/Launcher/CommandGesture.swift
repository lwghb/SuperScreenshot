import Foundation

public struct CommandGesture {
    private var pressedAt: Double?
    private var previousRelease: Double?
    private let maxHold: Double
    private let interval: Double
    public init(maxHold: Double = 0.4, interval: Double = 0.5) { self.maxHold = maxHold; self.interval = interval }
    public mutating func cancel() { pressedAt = nil; previousRelease = nil }
    public mutating func update(command: Bool, otherModifier: Bool, time: Double) -> Bool {
        if otherModifier { cancel(); return false }
        if command { if pressedAt == nil { pressedAt = time }; return false }
        guard let down = pressedAt else { return false }
        pressedAt = nil
        guard time >= down && time - down <= maxHold else { previousRelease = nil; return false }
        if let previous = previousRelease, down >= previous && down - previous <= interval { previousRelease = nil; return true }
        previousRelease = time
        return false
    }
}

/// Routing is independent of whether the app is the foreground app.
public struct CommandEventState {
    public enum Origin { case global, local }
    private var gesture: CommandGesture
    public init(maxHold: Double = 0.4, interval: Double = 0.5) { gesture = CommandGesture(maxHold: maxHold, interval: interval) }
    public mutating func cancel() { gesture.cancel() }
    public mutating func update(origin: Origin, globalListening: Bool, flagsChanged: Bool, keyCode: UInt16, command: Bool, otherModifier: Bool, time: Double) -> Bool {
        if origin == .local && globalListening { return false }
        guard flagsChanged, keyCode == 54 || keyCode == 55 else { gesture.cancel(); return false }
        return gesture.update(command: command, otherModifier: otherModifier, time: time)
    }
}
