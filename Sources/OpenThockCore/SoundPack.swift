import Foundation

/// A playable sound pack. Built-in packs are synthesized from a
/// `SwitchProfile`; custom packs are folders of recorded audio files that the
/// user imports.
public struct SoundPack: Identifiable, Hashable, Sendable {
    public enum Origin: String, Codable, Sendable {
        case builtIn
        case custom
    }

    public let id: String
    public let name: String
    public let family: SwitchFamily
    public let blurb: String
    public let origin: Origin

    /// Parameters for the synthesizer. `nil` for custom, sample-based packs.
    public let profile: SwitchProfile?

    /// Recorded key-down variants. Empty for built-in packs.
    public let downFiles: [URL]

    /// Recorded key-up variants. Empty for built-in packs.
    public let upFiles: [URL]

    public var isCustom: Bool { origin == .custom }

    public var directory: URL? {
        (downFiles.first ?? upFiles.first)?.deletingLastPathComponent()
    }

    public init(profile: SwitchProfile) {
        id = profile.id
        name = profile.name
        family = profile.family
        blurb = profile.blurb
        origin = .builtIn
        self.profile = profile
        downFiles = []
        upFiles = []
    }

    public init(
        id: String,
        name: String,
        family: SwitchFamily,
        blurb: String,
        downFiles: [URL],
        upFiles: [URL]
    ) {
        self.id = id
        self.name = name
        self.family = family
        self.blurb = blurb
        origin = .custom
        profile = nil
        self.downFiles = downFiles
        self.upFiles = upFiles
    }
}
