import Foundation
import OpenThockCore
import OpenThockPacks

/// Dependency-free checks for the synthesizer and catalog.
///
/// The Command Line Tools installation of Swift does not ship the XCTest or
/// Swift Testing macro plugins, so the repo carries its own tiny harness. Run
/// it with `swift run OpenThockChecks` or `./scripts/check.sh`.

private var failures = 0
private var checks = 0

private func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    if condition() {
        print("  ok   \(message)")
    } else {
        failures += 1
        print("  FAIL \(message)")
    }
}

private func section(_ title: String) {
    print("\n\(title)")
}

// MARK: - Catalog

section("Catalog")

check(SoundCatalog.all.count == 16, "catalog has 16 packs")
check(Set(SoundCatalog.all.map(\.id)).count == SoundCatalog.all.count, "pack ids are unique")
check(SoundCatalog.pack(withID: SoundCatalog.defaultID) != nil, "default pack exists")
check(
    SoundCatalog.all.allSatisfy { !$0.name.isEmpty && $0.bodyFrequency > 0 },
    "every pack has a name and a positive body frequency"
)

// MARK: - Rendering

section("Rendering")

for profile in SoundCatalog.all {
    for keyUp in [false, true] {
        let samples = Synthesizer.render(
            profile: profile,
            keyUp: keyUp,
            pitchScale: 1.0,
            seed: 42
        )
        let label = "\(profile.name) \(keyUp ? "up" : "down")"

        check(!samples.isEmpty, "\(label) rendered frames")
        check(samples.allSatisfy(\.isFinite), "\(label) has no NaN or infinity")

        let peak = samples.map { abs($0) }.max() ?? 0
        check(peak > 0.05, "\(label) is audible")
        check(peak <= 1.0, "\(label) does not clip")
    }
}

// MARK: - Variation

section("Variation")

let reference = SoundCatalog.defaultPack
let first = Synthesizer.render(profile: reference, seed: 99)
let second = Synthesizer.render(profile: reference, seed: 99)
check(first == second, "rendering is deterministic for the same seed")

let other = Synthesizer.render(profile: reference, seed: 100)
check(first != other, "different seeds produce different samples")

let down = Synthesizer.render(profile: reference, keyUp: false)
let up = Synthesizer.render(profile: reference, keyUp: true)
check(up.count < down.count, "key-up is shorter than key-down")
check(
    (up.map { abs($0) }.max() ?? 0) < (down.map { abs($0) }.max() ?? 0),
    "key-up is quieter than key-down"
)

section("Pitch variants")
check(Synthesizer.pitchScales(variation: true).count == 3, "variation produces 3 variants")
check(Synthesizer.pitchScales(variation: false).count == 1, "variation off produces 1 variant")

// MARK: - Packs

section("Sound packs")

check(SoundCatalog.builtInPacks.count == 16, "built-in catalog wraps 16 playable packs")
check(SoundCatalog.builtInPacks.allSatisfy { $0.profile != nil }, "built-in packs use synthesis")
check(SoundCatalog.builtInPacks.allSatisfy { !$0.isCustom }, "built-in packs are not custom")
check(SoundCatalog.defaultSoundPack.id == SoundCatalog.defaultID, "default sound pack resolves")

let fakeDown = URL(fileURLWithPath: "/tmp/down.wav")
let fakeUp = URL(fileURLWithPath: "/tmp/up.wav")
let custom = SoundPack(
    id: "my-pack",
    name: "My Pack",
    family: .tactile,
    blurb: "Recorded",
    downFiles: [fakeDown],
    upFiles: [fakeUp]
)
check(custom.isCustom, "custom pack is marked custom")
check(custom.profile == nil, "custom pack does not use synthesis")
check(custom.directory?.lastPathComponent == "tmp", "custom pack resolves its directory")

// MARK: - Pack library

section("Pack library")

let tempRoot = FileManager.default.temporaryDirectory
    .appendingPathComponent("openthock-checks-\(UUID().uuidString)", isDirectory: true)
let packsRoot = tempRoot.appendingPathComponent("Packs", isDirectory: true)
setenv("OPENTHOCK_PACKS_DIR", packsRoot.path, 1)

do {
    try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

    let source = tempRoot.appendingPathComponent("My Test Pack", isDirectory: true)
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)

    let sounds = URL(fileURLWithPath: "/System/Library/Sounds")
    let tink = sounds.appendingPathComponent("Tink.aiff")
    let pop = sounds.appendingPathComponent("Pop.aiff")
    let hasSystemSounds = FileManager.default.fileExists(atPath: tink.path)
        && FileManager.default.fileExists(atPath: pop.path)

    if hasSystemSounds {
        try FileManager.default.copyItem(
            at: tink,
            to: source.appendingPathComponent("down-1.aiff")
        )
        try FileManager.default.copyItem(
            at: pop,
            to: source.appendingPathComponent("up-1.aiff")
        )
    }

    let metadata = #"{"name":"My Test Pack","family":"tactile","blurb":"Checks"}"#
    try Data(metadata.utf8).write(
        to: source.appendingPathComponent("meta.json")
    )

    if hasSystemSounds {
        let imported = try PackLibrary.importPack(from: source)
        check(imported.name == "My Test Pack", "import keeps the pack name")
        check(imported.family == .tactile, "import reads pack metadata")
        check(imported.downFiles.count == 1, "import finds key-down samples")
        check(imported.upFiles.count == 1, "import finds key-up samples")
        check(
            PackLibrary.loadPacks().contains { $0.id == imported.id },
            "imported pack is listed"
        )

        try PackLibrary.delete(imported)
        check(PackLibrary.loadPacks().isEmpty, "deleting a pack removes it")

        let singleSource = tempRoot.appendingPathComponent("Single.aiff")
        try FileManager.default.copyItem(at: tink, to: singleSource)
        let single = try PackLibrary.importPack(from: singleSource)
        check(
            single.downFiles.count == 1 && single.isCustom,
            "single audio file becomes a pack"
        )
        check(single.upFiles.isEmpty, "single-sample pack has no release samples")
        try PackLibrary.delete(single)
    } else {
        check(false, "system sounds are available for the import test")
    }
} catch {
    check(false, "pack library threw: \(error)")
}

try? FileManager.default.removeItem(at: tempRoot)

// MARK: - Expressive intensity

section("Strike tiers")

check(StrikeTier.detect(in: "down-soft-1.wav") == .soft, "detects soft from filename")
check(StrikeTier.detect(in: "down-medium-2.wav") == .medium, "detects medium from filename")
check(StrikeTier.detect(in: "key-hard-3.wav") == .hard, "detects hard from filename")
check(StrikeTier.detect(in: "slam-1.wav") == .slam, "detects slam from filename")
check(StrikeTier.detect(in: "down-1.wav") == nil, "legacy sample has no tier")

section("Key groups")

check(KeyGroup.forKeyCode(49) == .space, "space key maps to space group")
check(KeyGroup.forKeyCode(36) == .enter, "return maps to enter group")
check(KeyGroup.forKeyCode(76) == .enter, "keypad enter maps to enter group")
check(KeyGroup.forKeyCode(51) == .backspace, "delete maps to backspace group")
check(KeyGroup.forKeyCode(55) == .modifier, "command maps to modifier group")
check(KeyGroup.forKeyCode(0) == .alpha, "letter keys map to alpha group")
check(
    KeyGroup.detect(in: "down-space-medium-1.wav") == .space,
    "detects space group from filename"
)
check(
    KeyGroup.detect(in: "down-alpha-soft-2.wav") == .alpha,
    "detects alpha group from filename"
)
check(KeyGroup.detect(in: "down-1.wav") == nil, "legacy sample has no group")

section("Typing intensity")

var intensity = TypingIntensity()
var tier = intensity.register(timestamp: 0)
check(tier == .medium, "first strike uses medium")

for index in 1...12 {
    tier = intensity.register(timestamp: Double(index) * 0.5)
}
check(tier == .soft, "slow typing settles on soft")

intensity.reset()
_ = intensity.register(timestamp: 0)
for index in 1...12 {
    tier = intensity.register(timestamp: Double(index) * 0.15)
}
check(tier == .medium, "normal typing stays medium")

intensity.reset()
_ = intensity.register(timestamp: 0)
for index in 1...12 {
    tier = intensity.register(timestamp: Double(index) * 0.05)
}
check(tier == .slam, "fast bursts ramp to slam")

intensity.reset()
check(intensity.tier == .medium, "reset returns to medium")

// MARK: - Summary

print("\n\(checks - failures)/\(checks) checks passed")

if failures > 0 {
    exit(1)
}
