import SwiftUI

/// The pinned bottom bar with the primary Start Session (or Save Changes) button.
/// It sits above the keyboard, so it is always reachable.
struct StartSessionBar: View {
    let isEditing: Bool
    let isWorking: Bool
    let errorCount: Int
    let action: () -> Void

    var body: some View {
        VStack(spacing: AdminStyle.Spacing.medium) {
            if errorCount > 0 {
                InlineError(message: errorCount == 1 ? "Fix 1 field above to continue."
                                                      : "Fix \(errorCount) fields above to continue.")
            }
            Button(action: action) {
                HStack(spacing: AdminStyle.Spacing.medium) {
                    if isWorking { ProgressView().tint(.white) }
                    Text(isEditing ? "Save Changes" : "Start Session")
                }
                .font(.title2.weight(.bold))
                .frame(maxWidth: .infinity, minHeight: Constants.Setup.startButtonHeight)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: Constants.Setup.cardCornerRadius))
            .disabled(isWorking)
            .accessibilityHint(isEditing ? "Saves and returns to the guest screen" : "Checks the setup and opens the booth to guests")
        }
        .padding(.horizontal, Constants.Setup.screenPadding)
        .padding(.vertical, AdminStyle.Spacing.regular)
        .background(.bar)
    }
}

#Preview("Start bar with errors", traits: .portrait) {
    VStack {
        Spacer()
        StartSessionBar(isEditing: false, isWorking: false, errorCount: 2, action: {})
    }
}
