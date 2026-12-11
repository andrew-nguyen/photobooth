import SwiftUI

/// A large in-app phone keypad: 1–9, then `+`, 0 and delete. Replaces the system `.phonePad`,
/// which on iPad is a tiny floating keypad. Keys are at least `Constants.Guest.minPrimaryTouchTarget`
/// tall, drawn like the guest screens' secondary buttons, and each has a VoiceOver label.
struct GuestNumberPad: View {
    let onKey: (PhonePadKey) -> Void
    /// Delete is dimmed when there is nothing to delete.
    let canDelete: Bool

    @ScaledMetric(relativeTo: .title) private var digitSize = GuestStyle.TypeScale.numberKey

    private static let rows: [[PhonePadKey]] = [
        [.digit(1), .digit(2), .digit(3)],
        [.digit(4), .digit(5), .digit(6)],
        [.digit(7), .digit(8), .digit(9)],
        [.plus, .digit(0), .delete],
    ]

    var body: some View {
        Grid(horizontalSpacing: GuestStyle.Layout.numberPadSpacing, verticalSpacing: GuestStyle.Layout.numberPadSpacing) {
            ForEach(Self.rows.indices, id: \.self) { row in
                GridRow {
                    ForEach(Self.rows[row], id: \.self) { key in
                        keyButton(key)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(GuestCopy.phonePadLabel)
    }

    private func keyButton(_ key: PhonePadKey) -> some View {
        Button { onKey(key) } label: {
            label(for: key)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(GuestSecondaryButtonStyle(height: GuestStyle.Size.numberKeyHeight, minWidth: 0))
        .disabled(key == .delete && !canDelete)
        .accessibilityLabel(key.accessibilityLabel)
    }

    @ViewBuilder private func label(for key: PhonePadKey) -> some View {
        switch key {
        case .digit(let digit):
            Text("\(digit)").font(.guest(digitSize, weight: .heavy)).monospacedDigit()
        case .plus:
            Text("+").font(.guest(digitSize, weight: .heavy))
        case .delete:
            Image(systemName: "delete.left.fill").font(.guest(digitSize, weight: .bold))
        }
    }
}

#Preview("Number pad", traits: .portrait) {
    ZStack {
        GuestBackground()
        GuestNumberPad(onKey: { _ in }, canDelete: true)
            .frame(maxWidth: GuestStyle.Layout.contentMaxWidth)
            .padding(GuestStyle.Layout.screenPadding)
    }
}
