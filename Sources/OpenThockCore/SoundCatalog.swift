import Foundation

/// The built-in switch catalog. Every entry is synthesized locally by
/// `Synthesizer`; no recordings are bundled or downloaded.
///
/// Switch names are used descriptively to evoke a familiar sound character.
/// They are trademarks of their respective owners, and OpenThock is not
/// affiliated with any of them.
public enum SoundCatalog {
    public static let defaultID = "nk-cream"

    public static let all: [SwitchProfile] = [
        SwitchProfile(
            id: "nk-cream",
            name: "NK Cream",
            family: .linear,
            blurb: "Deep, creamy thock",
            bodyFrequency: 120,
            bodyDecay: 0.085,
            clickAmount: 0.10,
            noiseAmount: 0.35,
            brightness: 0.78
        ),
        SwitchProfile(
            id: "turquoise-tealios",
            name: "Turquoise Tealios",
            family: .linear,
            blurb: "Smooth and glassy",
            bodyFrequency: 148,
            bodyDecay: 0.068,
            clickAmount: 0.18,
            noiseAmount: 0.45,
            brightness: 1.02
        ),
        SwitchProfile(
            id: "alpaca",
            name: "Alpaca",
            family: .linear,
            blurb: "Soft and rounded",
            bodyFrequency: 136,
            bodyDecay: 0.080,
            clickAmount: 0.08,
            noiseAmount: 0.30,
            brightness: 0.72
        ),
        SwitchProfile(
            id: "gateron-black-ink",
            name: "Gateron Black Ink",
            family: .linear,
            blurb: "Dark and heavy",
            bodyFrequency: 104,
            bodyDecay: 0.100,
            clickAmount: 0.07,
            noiseAmount: 0.30,
            brightness: 0.60
        ),
        SwitchProfile(
            id: "gateron-red-ink",
            name: "Gateron Red Ink V2",
            family: .linear,
            blurb: "Light and poppy",
            bodyFrequency: 126,
            bodyDecay: 0.078,
            clickAmount: 0.14,
            noiseAmount: 0.40,
            brightness: 0.86
        ),
        SwitchProfile(
            id: "cherry-mx-red",
            name: "Cherry MX Red PBT",
            family: .linear,
            blurb: "Crisp and clean",
            bodyFrequency: 152,
            bodyDecay: 0.062,
            clickAmount: 0.20,
            noiseAmount: 0.50,
            brightness: 1.00
        ),
        SwitchProfile(
            id: "cherry-mx-black",
            name: "Cherry MX Black PBT",
            family: .linear,
            blurb: "Low and sturdy",
            bodyFrequency: 114,
            bodyDecay: 0.092,
            clickAmount: 0.09,
            noiseAmount: 0.34,
            brightness: 0.68
        ),
        SwitchProfile(
            id: "cherry-mx-brown",
            name: "Cherry MX Brown PBT",
            family: .tactile,
            blurb: "Gentle bump",
            bodyFrequency: 166,
            bodyDecay: 0.058,
            clickAmount: 0.28,
            noiseAmount: 0.55,
            brightness: 1.08
        ),
        SwitchProfile(
            id: "holy-panda",
            name: "Holy Panda",
            family: .tactile,
            blurb: "Big tactile pop",
            bodyFrequency: 130,
            bodyDecay: 0.074,
            clickAmount: 0.44,
            noiseAmount: 0.60,
            brightness: 0.94
        ),
        SwitchProfile(
            id: "boba-u4t",
            name: "Boba U4T",
            family: .tactile,
            blurb: "Round and muted",
            bodyFrequency: 142,
            bodyDecay: 0.070,
            clickAmount: 0.33,
            noiseAmount: 0.48,
            brightness: 0.88
        ),
        SwitchProfile(
            id: "biscuit",
            name: "Biscuit",
            family: .tactile,
            blurb: "Buttery and warm",
            bodyFrequency: 156,
            bodyDecay: 0.060,
            clickAmount: 0.26,
            noiseAmount: 0.66,
            brightness: 1.16
        ),
        SwitchProfile(
            id: "cherry-mx-blue",
            name: "Cherry MX Blue PBT",
            family: .clicky,
            blurb: "Sharp, classic click",
            bodyFrequency: 184,
            bodyDecay: 0.050,
            clickAmount: 0.85,
            noiseAmount: 0.68,
            brightness: 1.45
        ),
        SwitchProfile(
            id: "kailh-box-navy",
            name: "Kailh Box Navy",
            family: .clicky,
            blurb: "Loud and authoritative",
            bodyFrequency: 176,
            bodyDecay: 0.055,
            clickAmount: 0.98,
            noiseAmount: 0.78,
            brightness: 1.58
        ),
        SwitchProfile(
            id: "blue-alps",
            name: "Blue Alps",
            family: .clicky,
            blurb: "Bright and metallic",
            bodyFrequency: 202,
            bodyDecay: 0.045,
            clickAmount: 0.90,
            noiseAmount: 0.84,
            brightness: 1.68
        ),
        SwitchProfile(
            id: "buckling-spring",
            name: "Buckling Spring",
            family: .buckling,
            blurb: "Pingy and nostalgic",
            bodyFrequency: 212,
            bodyDecay: 0.050,
            clickAmount: 0.72,
            noiseAmount: 0.90,
            brightness: 1.72
        ),
        SwitchProfile(
            id: "topre",
            name: "Topre PBT",
            family: .topre,
            blurb: "Deep, soft thock",
            bodyFrequency: 96,
            bodyDecay: 0.110,
            clickAmount: 0.12,
            noiseAmount: 0.44,
            brightness: 0.56
        )
    ]

    public static func pack(withID id: String) -> SwitchProfile? {
        all.first { $0.id == id }
    }

    public static var defaultPack: SwitchProfile {
        pack(withID: defaultID) ?? all[0]
    }

    /// All built-in packs, wrapped for playback alongside custom packs.
    public static let builtInPacks: [SoundPack] = all.map(SoundPack.init(profile:))

    public static func soundPack(withID id: String) -> SoundPack? {
        builtInPacks.first { $0.id == id }
    }

    public static var defaultSoundPack: SoundPack {
        soundPack(withID: defaultID) ?? builtInPacks[0]
    }
}
