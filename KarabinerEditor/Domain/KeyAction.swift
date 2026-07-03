// Core domain vocabulary: what a key can do. Pure values, no I/O.
import Foundation

/// A Karabiner-Elements key_code string, e.g. "spacebar", "a", "up_arrow".
typealias KeyCode = String

/// Modifier keys the UI offers (left-side variants only in v1, per spec).
enum Modifier: String, Codable, CaseIterable, Sendable {
    case shift = "left_shift"
    case control = "left_control"
    case option = "left_option"
    case command = "left_command"

    /// Mac keyboard glyph, used on keycap badges and in the editor.
    var symbol: String {
        switch self {
        case .shift: "⇧"
        case .control: "⌃"
        case .option: "⌥"
        case .command: "⌘"
        }
    }
}

/// What a key does in one phase (tap or hold).
enum KeyAction: Equatable, Codable, Sendable {
    /// Output a single key.
    case key(KeyCode)
    /// Act as one or more modifiers (e.g. hold A = Shift).
    case modifier([Modifier])
    /// Activate layer 1...5 while held. Valid only as a hold action on layer 0.
    case layer(Int)
    /// Output a key combo, e.g. Control-B.
    case shortcut(KeyCode, [Modifier])
    /// Launch an application by bundle identifier.
    case application(bundleID: String, name: String)
}
