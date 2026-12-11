import SwiftUI

/// Create (first launch) or change the admin PIN. Calls `onFinished` once the PIN is saved.
struct PINSetupView: View {
    @State private var model: PINSetupModel
    let onFinished: () -> Void
    var onCancel: (() -> Void)?

    init(model: PINSetupModel, onFinished: @escaping () -> Void, onCancel: (() -> Void)? = nil) {
        _model = State(initialValue: model)
        self.onFinished = onFinished
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(spacing: Constants.Setup.sectionSpacing) {
            if model.purpose == .create {
                welcome
            }
            PINPadView(
                title: model.title,
                subtitle: model.subtitle,
                enteredCount: model.entry.count,
                message: model.message,
                shakeTrigger: model.shakeCount,
                onDigit: model.enter(digit:),
                onDelete: model.deleteLast
            ) {
                footer
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea())
        .onChange(of: model.step) { _, step in
            if step == .done { onFinished() }
        }
    }

    private var welcome: some View {
        VStack(spacing: AdminStyle.Spacing.small) {
            Image(systemName: "camera.aperture")
                .font(.system(size: AdminStyle.Size.welcomeIcon))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Welcome to Photobooth")
                .font(.title2.weight(.semibold))
            Text("First, choose a PIN that keeps guests out of the settings.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder private var footer: some View {
        HStack(spacing: Constants.Setup.fieldSpacing) {
            if let onCancel {
                Button("Cancel", action: onCancel)
                    .font(.title3.weight(.semibold))
                    .frame(minHeight: Constants.Setup.fieldMinHeight)
            }
            if model.step == .confirm {
                Button("Start Over", action: model.startOver)
                    .font(.title3.weight(.semibold))
                    .frame(minHeight: Constants.Setup.fieldMinHeight)
                    .accessibilityHint("Choose a different PIN")
            }
        }
    }
}

#Preview("Create PIN") {
    PINSetupView(model: PINSetupModel(purpose: .create, pinStore: AppServices.fakes().pinStore), onFinished: {})
}

#Preview("Change PIN") {
    PINSetupView(model: PINSetupModel(purpose: .change, pinStore: AppServices.fakes().pinStore),
                 onFinished: {}, onCancel: {})
}
