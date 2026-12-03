import Foundation

/// A strike intensity tier. Tiered packs provide separate samples for each
/// level; flat packs only have a medium tier and ignore this value.
public enum StrikeTier: String, CaseIterable, Codable, Sendable {
    case soft
    case medium
    case hard
    case slam

    /// Detects a tier from a filename such as `down-hard-2.wav` or
    /// `soft-1.wav`. Returns `nil` for legacy files without a tier token.
    public static func detect(in filename: String) -> StrikeTier? {
        let base = (filename as NSString).deletingPathExtension.lowercased()
        let tokens = base.split(whereSeparator: {
            $0 == "-" || $0 == "_" || $0 == " "
        })
        for token in tokens {
            if let tier = StrikeTier(rawValue: String(token)) {
                return tier
            }
        }
        return nil
    }
}

/// Approximates typing intensity from inter-key timing.
///
/// This is deliberately not called "force": the MacBook accelerometer is not
/// read. Fast bursts ramp toward hard/slam, normal typing stays around medium,
/// and pauses decay toward soft. The result feels dynamic without changing
/// samples for flat packs.
public struct TypingIntensity: Sendable {
    public private(set) var energy: Double
    private var lastTimestamp: TimeInterval?

    public init() {
        energy = 0.45
    }

    /// Registers a key-down and returns the tier to use for it.
    @discardableResult
    public mutating func register(timestamp: TimeInterval) -> StrikeTier {
        defer { lastTimestamp = timestamp }

        guard let previous = lastTimestamp else {
            energy = 0.45
            return .medium
        }

        let interval = max(0, timestamp - previous)
        let target: Double

        switch interval {
        case ..<0.055:
            target = 1.00
        case ..<0.090:
            target = 0.85
        case ..<0.125:
            target = 0.68
        case ..<0.220:
            target = 0.45
        case ..<0.350:
            target = 0.28
        default:
            target = 0.10
        }

        let factor = target > energy ? 0.50 : 0.30
        energy += (target - energy) * factor
        energy = min(1, max(0, energy))
        return tier
    }

    public var tier: StrikeTier {
        switch energy {
        case ..<0.32:
            return .soft
        case ..<0.58:
            return .medium
        case ..<0.82:
            return .hard
        default:
            return .slam
        }
    }

    public mutating func reset() {
        lastTimestamp = nil
        energy = 0.45
    }
}
