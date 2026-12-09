import Foundation

/// A single key transition (press or release) for one physical key, as a
/// real `CGEventTap`'s `flagsChanged` callback would deliver it — modeled
/// here as a plain value so the double-tap timing window can be driven with
/// synthetic timestamps in tests, with no real keyboard or event tap
/// involved.
public struct KeyEvent: Equatable {
    public enum Kind: Equatable {
        case down
        case up
    }

    public let kind: Kind
    public let timestamp: TimeInterval

    public init(_ kind: Kind, at timestamp: TimeInterval) {
        self.kind = kind
        self.timestamp = timestamp
    }
}
