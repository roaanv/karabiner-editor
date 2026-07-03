// Static description of the ANSI US Mac laptop keyboard: rows of keycaps with
// Karabiner key_codes, display legends, and relative widths (1.0 = letter key,
// every row sums to 15.0 units).
import Foundation

struct LayoutKey: Identifiable, Sendable {
    var id: KeyCode { keyCode }
    let keyCode: KeyCode
    let legend: String
    let widthUnits: Double

    init(_ keyCode: KeyCode, _ legend: String, _ widthUnits: Double = 1.0) {
        self.keyCode = keyCode
        self.legend = legend
        self.widthUnits = widthUnits
    }

    /// True when the key should light up for a search query (legend or key_code).
    func matches(_ query: String) -> Bool {
        query.isEmpty
            || legend.localizedCaseInsensitiveContains(query)
            || keyCode.localizedCaseInsensitiveContains(query)
    }
}

enum KeyboardLayout {
    static let ansiUSMacLaptop: [[LayoutKey]] = [
        // Function row
        [LayoutKey("escape", "esc", 1.5)]
            + (1...12).map { LayoutKey("f\($0)", "F\($0)", 1.125) },
        // Number row
        [LayoutKey("grave_accent_and_tilde", "`")]
            + ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].map { LayoutKey($0, $0) }
            + [LayoutKey("hyphen", "-"), LayoutKey("equal_sign", "="),
               LayoutKey("delete_or_backspace", "delete", 2.0)],
        // Top letter row
        [LayoutKey("tab", "tab", 1.5)]
            + "qwertyuiop".map { LayoutKey(String($0), String($0).uppercased()) }
            + [LayoutKey("open_bracket", "["), LayoutKey("close_bracket", "]"),
               LayoutKey("backslash", "\\", 1.5)],
        // Home row
        [LayoutKey("caps_lock", "caps", 1.75)]
            + "asdfghjkl".map { LayoutKey(String($0), String($0).uppercased()) }
            + [LayoutKey("semicolon", ";"), LayoutKey("quote", "'"),
               LayoutKey("return_or_enter", "return", 2.25)],
        // Bottom letter row
        [LayoutKey("left_shift", "shift", 2.25)]
            + "zxcvbnm".map { LayoutKey(String($0), String($0).uppercased()) }
            + [LayoutKey("comma", ","), LayoutKey("period", "."), LayoutKey("slash", "/"),
               LayoutKey("right_shift", "shift", 2.75)],
        // Modifier row with arrow cluster
        [LayoutKey("fn", "fn"), LayoutKey("left_control", "ctrl"),
         LayoutKey("left_option", "opt"), LayoutKey("left_command", "cmd", 1.25),
         LayoutKey("spacebar", "space", 5.0),
         LayoutKey("right_command", "cmd", 1.25), LayoutKey("right_option", "opt"),
         LayoutKey("left_arrow", "←", 0.875), LayoutKey("down_arrow", "↓", 0.875),
         LayoutKey("up_arrow", "↑", 0.875), LayoutKey("right_arrow", "→", 0.875)],
    ]

    /// Legend lookup for badges and pickers ("a" → "A", "spacebar" → "space").
    static func legend(for keyCode: KeyCode) -> String {
        legendByKeyCode[keyCode] ?? keyCode
    }

    private static let legendByKeyCode: [KeyCode: String] = Dictionary(
        uniqueKeysWithValues: ansiUSMacLaptop.flatMap { $0 }.map { ($0.keyCode, $0.legend) }
    )
}
