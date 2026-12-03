import CoreGraphics
import Foundation

/// Physical key groups used by recorded packs. A real keyboard does not sound
/// the same on every key: space and enter carry stabilizers, backspace is
/// usually a different keycap, and modifiers sit at the edges of the case.
public enum KeyGroup: String, CaseIterable, Codable, Sendable {
    case alpha
    case space
    case enter
    case backspace
    case modifier

    public static func forKeyCode(_ keyCode: CGKeyCode) -> KeyGroup {
        switch keyCode {
        case 49:
            return .space
        case 36, 76:
            return .enter
        case 51:
            return .backspace
        case 54...63:
            return .modifier
        default:
            return .alpha
        }
    }

    /// Detects a group from filenames such as `down-space-medium-1.wav`.
    /// Returns `nil` for legacy packs without a group token.
    public static func detect(in filename: String) -> KeyGroup? {
        let base = (filename as NSString).deletingPathExtension.lowercased()
        let tokens = base.split(whereSeparator: {
            $0 == "-" || $0 == "_" || $0 == " "
        })
        for token in tokens {
            if let group = KeyGroup(rawValue: String(token)) {
                return group
            }
        }
        return nil
    }
}
