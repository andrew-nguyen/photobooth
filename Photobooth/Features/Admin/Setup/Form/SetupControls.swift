import SwiftUI

/// A titled card that groups related Setup fields.
struct SetupCard<Content: View>: View {
    let title: String
    var systemImage: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Constants.Setup.fieldSpacing) {
            Group {
                if let systemImage {
                    Label(title, systemImage: systemImage)
                } else {
                    Text(title)
                }
            }
            .font(.title3.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(Constants.Setup.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Constants.Setup.cardCornerRadius).fill(Color(.secondarySystemBackground)))
    }
}

/// A labelled text field with a large hit area, an optional caption, and an inline error.
/// With `lineLimit` above 1 it grows downwards and Return starts a new line.
struct SetupTextField<Accessory: View>: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var caption: String?
    var error: String?
    var lineLimit = 1
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: AdminStyle.Spacing.small) {
            Text(label).font(.headline)
            TextField(placeholder, text: $text, axis: lineLimit > 1 ? .vertical : .horizontal)
                .lineLimit(1...max(lineLimit, 1))
                .font(.title3)
                .textInputAutocapitalization(.words)
                .padding(.horizontal, AdminStyle.Spacing.regular)
                .padding(.vertical, lineLimit > 1 ? AdminStyle.Spacing.medium : 0)
                .frame(minHeight: Constants.Setup.fieldMinHeight)
                .background(
                    RoundedRectangle(cornerRadius: Constants.Setup.fieldCornerRadius)
                        .fill(Color(.systemBackground)))
                .overlay(
                    RoundedRectangle(cornerRadius: Constants.Setup.fieldCornerRadius)
                        .strokeBorder(error == nil ? Color.primary.opacity(AdminStyle.Opacity.fieldBorder) : Color.red,
                                      lineWidth: error == nil ? AdminStyle.Size.borderWidth : AdminStyle.Size.emphasisBorderWidth))
                .accessibilityLabel(label)
                .accessibilityHint(error ?? caption ?? "")
            HStack(alignment: .firstTextBaseline, spacing: AdminStyle.Spacing.medium) {
                if let error {
                    InlineError(message: error)
                } else if let caption {
                    Text(caption).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                accessory()
            }
        }
    }
}

extension SetupTextField where Accessory == EmptyView {
    init(label: String, placeholder: String, text: Binding<String>, caption: String? = nil, error: String? = nil,
         lineLimit: Int = 1) {
        self.init(label: label, placeholder: placeholder, text: text, caption: caption, error: error,
                  lineLimit: lineLimit) { EmptyView() }
    }
}

/// Red inline field error with an icon.
struct InlineError: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.callout.weight(.medium))
            .foregroundStyle(.red)
    }
}

/// A big − value + stepper: no tiny system stepper. VoiceOver adjusts it with swipe up/down.
struct LargeStepper: View {
    let label: String
    let value: Int
    let range: ClosedRange<Int>
    let format: (Int) -> String
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: AdminStyle.Spacing.regular) {
            Text(label).font(.headline)
            Spacer(minLength: AdminStyle.Spacing.small)
            stepButton("minus", enabled: value > range.lowerBound) { onChange(value - 1) }
            Text(format(value))
                .font(.title2.monospacedDigit().weight(.semibold))
                .frame(minWidth: AdminStyle.Size.stepperValueMinWidth)
                .contentTransition(.numericText(value: Double(value)))
            stepButton("plus", enabled: value < range.upperBound) { onChange(value + 1) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(format(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(value + 1, range.upperBound))
            case .decrement: onChange(max(value - 1, range.lowerBound))
            @unknown default: break
            }
        }
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .frame(width: Constants.Setup.stepperButtonSize, height: Constants.Setup.stepperButtonSize)
                .background(Circle().fill(Color(.tertiarySystemFill)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : AdminStyle.Opacity.disabled)
    }
}
