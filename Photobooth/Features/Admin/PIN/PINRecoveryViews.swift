import SwiftUI

/// Whether the admin typed the "Reset Photobooth" confirmation. Pure, for tests.
enum ResetConfirmation {
    static func matches(_ typed: String, phrase: String = Constants.Admin.resetConfirmationPhrase) -> Bool {
        typed.trimmed.uppercased() == phrase.uppercased()
    }
}

/// Secure storage (the Keychain) could not be read. Fails closed: it never offers Create PIN,
/// because a read error says nothing about whether a PIN exists.
struct SecureStorageUnavailableView: View {
    let onRetry: () -> Void
    /// Back to the guests when shown over a running event; `nil` otherwise.
    var onCancel: (() -> Void)?

    var body: some View {
        AdminNoticeScreen(
            systemImage: "lock.trianglebadge.exclamationmark",
            title: "Secure storage isn’t available right now",
            message: "Photobooth can’t check the admin PIN at the moment. This usually clears up on its own. "
                + "Try again in a moment, or restart the iPad if it keeps happening.") {
            Button("Retry", action: onRetry)
                .font(.title3.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .frame(minHeight: Constants.Setup.fieldMinHeight)
            if let onCancel {
                Button("Back to Guests", action: onCancel)
                    .font(.title3.weight(.semibold))
                    .frame(minHeight: Constants.Setup.fieldMinHeight)
            }
        }
    }
}

/// The saved PIN record exists but can't be read, so nobody can unlock settings.
///
/// Recovery trade-off: Keychain items survive deleting the app, so "reinstall" doesn't help; the
/// only way back in is to erase the unreadable record. Anyone standing at the iPad while this
/// screen shows could do that, so a reset deliberately erases everything a new PIN would unlock
/// (the current session and recent sessions) and needs the confirmation word typed. It appears
/// only for a record that is present but unreadable, never when the PIN is merely absent or
/// storage is temporarily unavailable, so it is not a way around a working PIN. Photos already
/// saved to the album are not touched.
struct PINUnreadableView: View {
    /// Erases and returns to Create PIN. Throws if the erase failed.
    let onReset: () throws -> Void
    var onCancel: (() -> Void)?

    @State private var typed = ""
    @State private var errorMessage: String?

    private var phrase: String { Constants.Admin.resetConfirmationPhrase }

    var body: some View {
        AdminNoticeScreen(
            systemImage: "exclamationmark.lock.fill",
            title: "The admin PIN can’t be read",
            message: "The saved PIN on this iPad is damaged, so settings can’t be unlocked. "
                + "Resetting Photobooth erases the PIN, the current session and recent sessions, then asks for a new PIN. "
                + "Photos already in the album are kept.") {
            TextField("Type \(phrase) to confirm", text: $typed)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(.title3)
                .multilineTextAlignment(.center)
                .frame(maxWidth: AdminStyle.Size.confirmationFieldWidth, minHeight: Constants.Setup.fieldMinHeight)
                .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: Constants.Setup.fieldCornerRadius))
                .accessibilityLabel("Confirmation")
                .accessibilityHint("Type \(phrase) to allow the reset")
            if let errorMessage {
                Text(errorMessage).font(.headline).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            Button("Reset Photobooth", role: .destructive, action: reset)
                .font(.title3.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .disabled(!ResetConfirmation.matches(typed))
                .frame(minHeight: Constants.Setup.fieldMinHeight)
            if let onCancel {
                Button("Back to Guests", action: onCancel)
                    .font(.title3.weight(.semibold))
                    .frame(minHeight: Constants.Setup.fieldMinHeight)
            }
        }
    }

    private func reset() {
        do {
            try onReset()
        } catch {
            AppLog.pin.error("Reset Photobooth failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = (error as? UserFacingError)?.userMessage ?? "Photobooth could not be reset. Please try again."
        }
    }
}

/// Shared layout for full-screen admin notices: icon, title, explanation, actions.
private struct AdminNoticeScreen<Actions: View>: View {
    let systemImage: String
    let title: String
    let message: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: Constants.Setup.sectionSpacing) {
            Image(systemName: systemImage)
                .font(.system(size: AdminStyle.Size.welcomeIcon))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(title)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            actions()
        }
        .frame(maxWidth: AdminStyle.Size.noticeMaxWidth)
        .padding(Constants.Setup.screenPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea())
    }
}

#Preview("Storage unavailable") {
    SecureStorageUnavailableView(onRetry: {}, onCancel: {})
}

#Preview("PIN unreadable") {
    PINUnreadableView(onReset: {})
}
