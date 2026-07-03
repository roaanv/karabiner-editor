// The virtual ANSI US Mac laptop keyboard. Keys show tap (bottom) and hold
// (top) badges for the selected layer; clicking a key selects it for editing.
import SwiftUI

struct KeyboardView: View {
    let model: AppModel

    private static let spacing: CGFloat = 6

    var body: some View {
        VStack(spacing: Self.spacing) {
            ForEach(Array(KeyboardLayout.ansiUSMacLaptop.enumerated()), id: \.offset) { _, row in
                HStack(spacing: Self.spacing) {
                    ForEach(row) { key in
                        KeyCapView(key: key, model: model, spacing: Self.spacing)
                    }
                }
            }
        }
    }
}

struct KeyCapView: View {
    let key: LayoutKey
    let model: AppModel
    let spacing: CGFloat

    private static let unit: CGFloat = 52
    private static let height: CGFloat = 46

    private var width: CGFloat {
        // Wider keys absorb the spacing they span so all rows align exactly.
        Self.unit * key.widthUnits + spacing * (key.widthUnits - 1)
    }

    var body: some View {
        let badge = model.badge(for: key.keyCode)
        let isSelected = model.selectedKey == key.keyCode
        let isMapped = badge.tap != nil || badge.hold != nil

        VStack(spacing: 1) {
            badgeText(badge.hold, prefix: "hold")
            HStack(spacing: 2) {
                if let combo = model.comboBadge(for: key.keyCode) {
                    // The mapping fires on modifiers+key; the bare key is normal.
                    Text(combo)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.orange)
                }
                Text(key.legend)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            badgeText(badge.tap, prefix: "tap")
        }
        .padding(.horizontal, 3)
        .frame(width: width, height: Self.height)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isMapped ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.15),
                              lineWidth: isSelected ? 2 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .onTapGesture {
            model.selectedKey = key.keyCode
        }
        .help(help(badge))
    }

    @ViewBuilder
    private func badgeText(_ text: String?, prefix: String) -> some View {
        Text(text ?? " ")
            .font(.system(size: 9))
            .foregroundStyle(Color.accentColor)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .opacity(text == nil ? 0 : 1)
            .accessibilityLabel(text.map { "\(prefix): \($0)" } ?? "")
    }

    private func help(_ badge: (tap: String?, hold: String?)) -> String {
        var parts: [String] = []
        if let tap = badge.tap { parts.append("tap: \(tap)") }
        if let hold = badge.hold { parts.append("hold: \(hold)") }
        return parts.isEmpty ? key.legend : parts.joined(separator: "  ·  ")
    }
}
