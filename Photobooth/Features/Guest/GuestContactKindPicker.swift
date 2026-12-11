import SwiftUI

/// A big two-way Text / Email choice. The system segmented control is too small for a kiosk,
/// so this draws its own, while still reading to VoiceOver as selectable buttons.
struct GuestContactKindPicker: View {
    let selection: ContactKind
    let onSelect: (ContactKind) -> Void

    @ScaledMetric(relativeTo: .title) private var labelSize = GuestStyle.TypeScale.button
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ContactKind.allCases) { kind in
                segment(for: kind)
            }
        }
        .padding(GuestStyle.Size.segmentInset)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(GuestStyle.Palette.outline, lineWidth: GuestStyle.Effects.buttonBorderWidth))
        .environment(\.colorScheme, .dark)
        .animation(GuestStyle.Motion.screenChange, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(GuestCopy.contactChoiceLabel)
    }

    private func segment(for kind: ContactKind) -> some View {
        let isSelected = kind == selection
        let configuration = GuestContactFieldConfiguration(kind: kind)
        return Button {
            onSelect(kind)
        } label: {
            Label(kind.title, systemImage: configuration.systemImage)
                .font(.guest(labelSize, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(GuestStyle.TypeScale.minimumScaleFactor)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: GuestStyle.Size.actionHeight - 2 * GuestStyle.Size.segmentInset)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(GuestStyle.Palette.accent)
                            .matchedGeometryEffect(id: "selection", in: highlight)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.title)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

private struct ContactKindPickerPreview: View {
    @State private var kind = ContactKind.text

    var body: some View {
        ZStack {
            GuestBackground()
            GuestContactKindPicker(selection: kind) { kind = $0 }
                .padding(GuestStyle.Layout.screenPadding)
        }
    }
}

#Preview("Contact picker", traits: .portrait) {
    ContactKindPickerPreview()
}
