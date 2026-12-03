import AVFoundation
import Foundation
import OpenThockCore

/// Scans, imports and deletes custom sound packs.
///
/// A custom pack is a folder inside
/// `~/Library/Application Support/OpenThock/Packs` containing audio files:
///
/// - `down.wav`, `down-2.wav`, … (or `keydown*`, `press*`) for key presses.
/// - `up.wav`, `up-2.wav`, … (or `keyup*`, `release*`) for key releases.
/// - An optional `meta.json` with `name`, `family` and `blurb`.
///
/// Any other audio file in the folder is treated as a key-down sample. If no
/// key-up recordings exist, the audio engine derives a softer release from the
/// key-down samples.
public enum PackLibrary {
    public static let supportedExtensions: Set<String> = [
        "wav", "wave", "aiff", "aif", "aifc", "caf", "m4a", "mp3"
    ]

    static let maxVariants = 48

    public static var rootURL: URL {
        if let override = ProcessInfo.processInfo.environment["OPENTHOCK_PACKS_DIR"],
           !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }

        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser

        return base
            .appendingPathComponent("OpenThock", isDirectory: true)
            .appendingPathComponent("Packs", isDirectory: true)
    }

    /// Moves packs from the pre-rename `OpenKeystroke` folder so imported and
    /// recorded packs survive the move to OpenThock. Safe to call repeatedly.
    static func migrateLegacyPacksIfNeeded() {
        guard ProcessInfo.processInfo.environment["OPENTHOCK_PACKS_DIR"] == nil else {
            return
        }

        let fileManager = FileManager.default
        let applicationSupport = rootURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let legacyRoot = applicationSupport
            .appendingPathComponent("OpenKeystroke", isDirectory: true)
            .appendingPathComponent("Packs", isDirectory: true)

        guard let entries = try? fileManager.contentsOfDirectory(
            at: legacyRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)

        for entry in entries {
            let destination = rootURL.appendingPathComponent(entry.lastPathComponent)
            guard !fileManager.fileExists(atPath: destination.path) else { continue }
            try? fileManager.moveItem(at: entry, to: destination)
        }
    }

    private struct Metadata: Codable {
        var name: String?
        var family: SwitchFamily?
        var blurb: String?
    }

    // MARK: - Loading

    public static func ensureRoot() throws {
        try FileManager.default.createDirectory(
            at: rootURL,
            withIntermediateDirectories: true
        )
    }

    public static func loadPacks() -> [SoundPack] {
        migrateLegacyPacksIfNeeded()

        do {
            try ensureRoot()
        } catch {
            NSLog("OpenThock: could not create packs folder: \(error)")
            return []
        }

        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return entries
            .sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent)
                    == .orderedAscending
            }
            .compactMap { loadPack(at: $0) }
    }

    static func loadPack(at directory: URL) -> SoundPack? {
        let isDirectory = (try? directory.resourceValues(forKeys: [.isDirectoryKey]))?
            .isDirectory ?? false
        guard isDirectory else { return nil }

        let audioFiles = files(in: directory)
        guard !audioFiles.isEmpty else { return nil }

        let classified = classify(audioFiles)
        let fallback = classified.unknown.isEmpty && classified.down.isEmpty
            ? audioFiles
            : classified.unknown
        let downCandidates = classified.down.isEmpty ? fallback : classified.down

        let downFiles = downCandidates
            .filter(isDecodable)
            .prefix(maxVariants)
            .map(\.self)

        guard !downFiles.isEmpty else {
            NSLog("OpenThock: skipping pack without decodable samples: \(directory.path)")
            return nil
        }

        let upFiles = classified.up
            .filter(isDecodable)
            .prefix(maxVariants)
            .map(\.self)

        let metadata = loadMetadata(from: directory)
        let folderName = directory.lastPathComponent
        let displayName = metadata?.name?.trimmedNonEmpty ?? folderName
        let family = metadata?.family ?? .linear
        let blurb = metadata?.blurb?.trimmedNonEmpty
            ?? "Imported · \(downFiles.count) sample\(downFiles.count == 1 ? "" : "s")"

        return SoundPack(
            id: folderName,
            name: displayName,
            family: family,
            blurb: blurb,
            downFiles: Array(downFiles),
            upFiles: Array(upFiles)
        )
    }

    // MARK: - Import

    @discardableResult
    public static func importPack(from source: URL) throws -> SoundPack {
        try ensureRoot()

        let source = source.standardizedFileURL
        let rootPath = rootURL.standardizedFileURL.path
        guard !source.path.hasPrefix(rootPath + "/") else {
            throw PackError.alreadyImported
        }

        let isDirectory = (try? source.resourceValues(forKeys: [.isDirectoryKey]))?
            .isDirectory ?? false

        if isDirectory {
            return try importDirectory(source)
        } else {
            return try importSingleFile(source)
        }
    }

    private static func importDirectory(_ source: URL) throws -> SoundPack {
        let audioFiles = files(in: source)
        let classified = classify(audioFiles)
        let downCandidates = classified.down.isEmpty
            ? (classified.unknown.isEmpty ? audioFiles : classified.unknown)
            : classified.down

        guard downCandidates.contains(where: isDecodable) else {
            throw PackError.noPlayableSamples
        }

        let destination = uniqueDirectory(for: source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: destination)

        // Preserve the original folder name for display even if the destination
        // had to get a numeric suffix.
        let metaURL = destination.appendingPathComponent("meta.json")
        if !FileManager.default.fileExists(atPath: metaURL.path) {
            let metadata = Metadata(name: source.lastPathComponent, family: nil, blurb: nil)
            try? writeMetadata(metadata, to: metaURL)
        }

        guard let pack = loadPack(at: destination) else {
            try? FileManager.default.removeItem(at: destination)
            throw PackError.noPlayableSamples
        }
        return pack
    }

    private static func importSingleFile(_ source: URL) throws -> SoundPack {
        guard isDecodable(source) else {
            throw PackError.noPlayableSamples
        }

        let baseName = source.deletingPathExtension().lastPathComponent
        let destination = uniqueDirectory(for: baseName)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        let ext = source.pathExtension.isEmpty ? "wav" : source.pathExtension
        let fileURL = destination.appendingPathComponent("down.\(ext)")
        try FileManager.default.copyItem(at: source, to: fileURL)

        let metadata = Metadata(name: baseName, family: nil, blurb: "Imported single sample")
        try? writeMetadata(metadata, to: destination.appendingPathComponent("meta.json"))

        guard let pack = loadPack(at: destination) else {
            try? FileManager.default.removeItem(at: destination)
            throw PackError.noPlayableSamples
        }
        return pack
    }

    // MARK: - Delete

    public static func delete(_ pack: SoundPack) throws {
        guard pack.isCustom, let directory = pack.directory else {
            throw PackError.notCustom
        }

        let rootPath = rootURL.standardizedFileURL.path
        let path = directory.standardizedFileURL.path
        guard path.hasPrefix(rootPath + "/") else {
            throw PackError.notCustom
        }

        try FileManager.default.removeItem(at: directory)
    }

    // MARK: - Helpers

    private static func files(in directory: URL) -> [URL] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return entries
            .filter { supportedExtensions.contains($0.pathExtension.lowercased()) }
            .sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent)
                    == .orderedAscending
            }
    }

    private static func classify(_ files: [URL]) -> (down: [URL], up: [URL], unknown: [URL]) {
        var down: [URL] = []
        var up: [URL] = []
        var unknown: [URL] = []

        for file in files {
            let name = file.deletingPathExtension().lastPathComponent.lowercased()
            if name.hasPrefix("down") || name.hasPrefix("keydown") || name.hasPrefix("press") {
                down.append(file)
            } else if name.hasPrefix("up") || name.hasPrefix("keyup") || name.hasPrefix("release") {
                up.append(file)
            } else {
                unknown.append(file)
            }
        }

        return (down, up, unknown)
    }

    private static func isDecodable(_ url: URL) -> Bool {
        (try? AVAudioFile(forReading: url)) != nil
    }

    private static func loadMetadata(from directory: URL) -> Metadata? {
        let url = directory.appendingPathComponent("meta.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Metadata.self, from: data)
    }

    private static func writeMetadata(_ metadata: Metadata, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(metadata).write(to: url, options: .atomic)
    }

    private static func uniqueDirectory(for name: String) -> URL {
        let base = sanitized(name)
        var candidate = rootURL.appendingPathComponent(base, isDirectory: true)
        var counter = 2

        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = rootURL.appendingPathComponent("\(base) \(counter)", isDirectory: true)
            counter += 1
        }
        return candidate
    }

    private static func sanitized(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(
            CharacterSet(charactersIn: " -_")
        )
        let scalars = name.unicodeScalars.map { scalar -> Character in
            allowed.contains(scalar) ? Character(scalar) : "-"
        }
        let joined = String(scalars)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let collapsed = joined.replacingOccurrences(
            of: " +",
            with: " ",
            options: .regularExpression
        )
        return collapsed.isEmpty ? "Imported Pack" : String(collapsed.prefix(64))
    }
}

public enum PackError: LocalizedError {
    case alreadyImported
    case noPlayableSamples
    case notCustom

    public var errorDescription: String? {
        switch self {
        case .alreadyImported:
            return "That folder is already inside the OpenThock packs library."
        case .noPlayableSamples:
            return "No playable audio found. Use WAV, AIFF, CAF, M4A or MP3 files."
        case .notCustom:
            return "Only imported packs can be deleted."
        }
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
