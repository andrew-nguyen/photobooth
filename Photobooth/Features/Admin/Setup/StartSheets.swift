import SwiftUI

/// Explains, in plain words, which permissions are missing and how to fix them.
struct PermissionProblemsView: View {
    let problems: [PermissionProblem]
    let onCheckAgain: () -> Void
    /// Offered only when the camera works and Photos alone is missing.
    let onStartWithoutSaving: (() -> Void)?
    let onClose: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Constants.Setup.sectionSpacing) {
            Text("Before guests can start")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            ForEach(problems) { problem in
                Label {
                    VStack(alignment: .leading, spacing: AdminStyle.Spacing.tight) {
                        Text(problem.title).font(.headline)
                        Text(problem.explanation).font(.body)
                    }
                } icon: {
                    Image(systemName: problem.systemImage).font(.title2).foregroundStyle(.tint)
                }
            }
            if problems.contains(where: \.isFixableInSettings) {
                Text("In Settings, turn on access for Photobooth, then come back and tap Check Again.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            buttons
        }
        .padding(Constants.Setup.screenPadding)
    }

    private var buttons: some View {
        VStack(spacing: AdminStyle.Spacing.medium) {
            if problems.contains(where: \.isFixableInSettings) {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text("Open Settings").frame(maxWidth: .infinity, minHeight: Constants.Setup.fieldMinHeight)
                }
                .buttonStyle(.borderedProminent)
            }
            Button(action: onCheckAgain) {
                Text("Check Again").frame(maxWidth: .infinity, minHeight: Constants.Setup.fieldMinHeight)
            }
            .buttonStyle(.bordered)
            if let onStartWithoutSaving {
                Button("Start without saving to Photos", action: onStartWithoutSaving)
                    .frame(minHeight: Constants.Setup.chipMinHeight)
            }
            Button("Not Now", role: .cancel, action: onClose)
                .frame(minHeight: Constants.Setup.chipMinHeight)
        }
        .font(.title3.weight(.semibold))
    }
}

/// The reminder shown after a new session is saved, before guests take over.
struct GuidedAccessReminderView: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: Constants.Setup.sectionSpacing) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: AdminStyle.Size.reminderIcon))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Lock the iPad for guests")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("Triple-click the top button to start Guided Access.")
                .font(.title2)
                .multilineTextAlignment(.center)
            Text("It keeps guests inside Photobooth. If it isn’t set up yet, turn it on in Settings › Accessibility › Guided Access.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(action: onContinue) {
                Text("Open the Booth")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: Constants.Setup.startButtonHeight)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(Constants.Setup.screenPadding * AdminStyle.Spacing.sheetPaddingScale)
        .interactiveDismissDisabled()
    }
}

#Preview("Permissions") {
    PermissionProblemsView(problems: [.camera(.denied), .photos(.notDetermined)],
                           onCheckAgain: {}, onStartWithoutSaving: nil, onClose: {})
}

#Preview("Guided Access") {
    GuidedAccessReminderView(onContinue: {})
}
