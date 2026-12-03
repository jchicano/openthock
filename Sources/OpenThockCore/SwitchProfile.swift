import Foundation

/// The family of a mechanical switch. Used for grouping in the UI and for
/// adding family-specific character (metallic ping, deeper body, etc.).
public enum SwitchFamily: String, CaseIterable, Codable, Sendable {
    case linear
    case tactile
    case clicky
    case topre
    case buckling

    public var label: String {
        switch self {
        case .linear: return "Linear"
        case .tactile: return "Tactile"
        case .clicky: return "Clicky"
        case .topre: return "Topre"
        case .buckling: return "Buckling"
        }
    }
}

/// Everything the synthesizer needs to build the sound of one switch.
///
/// The built-in catalog is synthesized at runtime, so the app ships without
/// audio assets and every keystroke is generated from these parameters.
public struct SwitchProfile: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let family: SwitchFamily
    public let blurb: String

    /// Fundamental frequency of the low "thock" body, in Hz.
    public let bodyFrequency: Double
    /// Time constant of the body decay, in seconds.
    public let bodyDecay: Double
    /// Amount of sharp high-frequency click (0...1).
    public let clickAmount: Double
    /// Amount of band-passed noise that gives the switch its texture (0...1).
    public let noiseAmount: Double
    /// Multiplier for the noise and click center frequencies.
    public let brightness: Double

    public init(
        id: String,
        name: String,
        family: SwitchFamily,
        blurb: String,
        bodyFrequency: Double,
        bodyDecay: Double,
        clickAmount: Double,
        noiseAmount: Double,
        brightness: Double
    ) {
        self.id = id
        self.name = name
        self.family = family
        self.blurb = blurb
        self.bodyFrequency = bodyFrequency
        self.bodyDecay = bodyDecay
        self.clickAmount = clickAmount
        self.noiseAmount = noiseAmount
        self.brightness = brightness
    }
}
