import SwiftUI

/// The admin PIN pad over a solid background. Shows a live countdown while locked out.
/// `onCancel` is nil when there is nothing to go back to (no session running).
struct AdminGateView: View {
    let model: AdminGateModel
    let onUnlock: () -> Void
    var onCancel: (() -> Void)?

    var body: some View {
        TimelineView(.periodic(from: .now, by: Constants.Admin.lockoutTick)) { context in
            pad(at: context.date)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea())
        .onAppear { model.clearEntry() }
    }

    private func pad(at date: Date) -> some View {
        // Reading `date` ties the refresh to the timeline tick; the model uses its own clock.
        _ = date
        let lockedOut = model.isLockedOut
        return PINPadView(
            title: "Enter admin PIN",
            subtitle: lockedOut ? "" : "Settings are for the event host.",
            enteredCount: model.entry.count,
            message: lockedOut ? lockoutMessage : model.message,
            isDisabled: lockedOut,
            shakeTrigger: model.shakeCount,
            onDigit: { digit in
                if model.enter(digit: digit) == .unlocked { onUnlock() }
            },
            onDelete: model.deleteLast
        ) {
            if let onCancel {
                Button(action: onCancel) {
                    Text("Cancel")
                        .font(.title3.weight(.semibold))
                        .frame(minWidth: Constants.Guest.minPrimaryTouchTarget * 2,
                               minHeight: Constants.Setup.fieldMinHeight)
                }
                .buttonStyle(.bordered)
                .accessibilityHint("Returns to the guest screen")
            }
        }
    }

    private var lockoutMessage: String {
        let seconds = model.lockoutSecondsRemaining
        return "Too many wrong tries. Try again in \(seconds) \(seconds == 1 ? "second" : "seconds")."
    }
}

#Preview("Gate") {
    AdminGateView(model: AdminGateModel(verify: { $0 == "1234" }), onUnlock: {}, onCancel: {})
}
