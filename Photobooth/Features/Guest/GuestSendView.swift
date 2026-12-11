import SwiftUI

/// Text / Email choice, one contact field, Send (enabled only for a valid entry) and Skip.
///
/// Text: the field is display-only (never focusable, so no system keyboard) and the app's large
/// `GuestNumberPad` edits the number. Email: the field takes the system email keyboard, and the
/// content sits at the top so the keyboard never covers Send or Skip. Sized to fit a portrait
/// 11-inch iPad without scrolling in both modes.
struct GuestSendView: View {
    let kind: ContactKind
    @Binding var contact: String
    let isContactValid: Bool
    let onSelectKind: (ContactKind) -> Void
    let onPhoneKey: (PhonePadKey) -> Void
    let onSubmit: () -> Void
    let onSkip: () -> Void

    @FocusState private var isFieldFocused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = GuestStyle.TypeScale.title
    @ScaledMetric(relativeTo: .title) private var fieldSize = GuestStyle.TypeScale.field
    @ScaledMetric(relativeTo: .title) private var buttonSize = GuestStyle.TypeScale.button

    private var field: GuestContactFieldConfiguration { GuestContactFieldConfiguration(kind: kind) }

    var body: some View {
        VStack(spacing: GuestStyle.Layout.sendSpacing) {
            Text(GuestCopy.sendTitle)
                .font(.guest(titleSize, weight: .black))
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(GuestStyle.TypeScale.minimumScaleFactor)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            GuestContactKindPicker(selection: kind, onSelect: onSelectKind)
            contactField
            if field.usesInAppNumberPad {
                GuestNumberPad(onKey: onPhoneKey, canDelete: !contact.isEmpty)
            }
            actions
            Spacer(minLength: 0)
        }
        .frame(maxWidth: GuestStyle.Layout.contentMaxWidth)
        .padding(.top, GuestStyle.Layout.reservedCorner)
        .padding(.horizontal, GuestStyle.Layout.screenPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { isFieldFocused = !field.usesInAppNumberPad }
        .onChange(of: kind) { isFieldFocused = !field.usesInAppNumberPad }
    }

    private var contactField: some View {
        HStack(spacing: GuestStyle.Layout.itemSpacing) {
            Image(systemName: field.systemImage)
                .font(.guest(fieldSize))
                .foregroundStyle(GuestStyle.Palette.accent)
                .accessibilityHidden(true)
            if field.usesInAppNumberPad {
                phoneDisplay
            } else {
                emailField
            }
            if isContactValid {
                Image(systemName: "checkmark.circle.fill")
                    .font(.guest(fieldSize))
                    .foregroundStyle(GuestStyle.Palette.valid)
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, GuestStyle.Layout.panelPadding)
        .frame(minHeight: GuestStyle.Size.textFieldHeight)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: GuestStyle.Layout.panelCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: GuestStyle.Layout.panelCornerRadius)
                .strokeBorder(isFieldFocused || field.usesInAppNumberPad ? GuestStyle.Palette.accent : GuestStyle.Palette.outline,
                              lineWidth: GuestStyle.Effects.secondaryBorderWidth))
        .environment(\.colorScheme, .dark)
        .animation(GuestStyle.Motion.bannerChange, value: isContactValid)
    }

    /// The typed number, lightly grouped. Plain text, so it can never take focus.
    private var phoneDisplay: some View {
        Text(contact.isEmpty ? field.placeholder : PhoneEntry.displayText(for: contact))
            .font(.guest(fieldSize, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(GuestStyle.TypeScale.minimumScaleFactor)
            .foregroundStyle(contact.isEmpty ? GuestStyle.Palette.secondaryText : .white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(field.accessibilityLabel)
            .accessibilityValue(contact.isEmpty ? GuestCopy.emptyField : PhoneEntry.accessibilityValue(for: contact))
    }

    /// Fills the field's box so any tap on it lands on the text field itself (no extra tap gesture).
    private var emailField: some View {
        TextField(field.placeholder, text: $contact)
            .font(.guest(fieldSize, weight: .semibold))
            .foregroundStyle(.white)
            .keyboardType(field.keyboardType)   // No textContentType: see GuestContactFieldConfiguration.
            .textInputAutocapitalization(TextInputAutocapitalization(field.autocapitalization) ?? .never)
            .autocorrectionDisabled(field.autocorrectionDisabled)
            .submitLabel(.send)
            .focused($isFieldFocused)
            .onSubmit { if isContactValid { onSubmit() } }
            .frame(maxWidth: .infinity, minHeight: GuestStyle.Size.textFieldHeight)
            .accessibilityLabel(field.accessibilityLabel)
    }

    private var actions: some View {
        HStack(spacing: GuestStyle.Layout.itemSpacing) {
            Button(action: onSkip) {
                Text(GuestCopy.skipButton)
                    .font(.guest(buttonSize, weight: .bold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GuestSecondaryButtonStyle(minWidth: 0))
            .accessibilityHint(GuestCopy.skipHint)
            Button(action: onSubmit) {
                Label(GuestCopy.sendSubmit, systemImage: "paperplane.fill")
                    .font(.guest(buttonSize, weight: .heavy))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GuestPrimaryButtonStyle(minWidth: 0))
            .disabled(!isContactValid)
            .accessibilityHint(GuestCopy.sendSubmitHint)
        }
    }
}

private struct SendPreview: View {
    @State private var kind = ContactKind.text
    @State private var contact = ""

    var body: some View {
        ZStack {
            GuestBackground()
            GuestSendView(
                kind: kind, contact: $contact, isContactValid: ContactValidator().isValid(contact, kind: kind),
                onSelectKind: { kind = $0; contact = "" },
                onPhoneKey: { contact = PhoneEntry.applying($0, to: contact) }, onSubmit: {}, onSkip: {})
        }
    }
}

#Preview("Send", traits: .portrait) {
    SendPreview()
}
