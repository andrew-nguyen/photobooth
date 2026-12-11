import SwiftUI

/// The session's caption font: one chip per font, each lettered in its own face, scrolling sideways.
struct CaptionFontPicker: View {
    @Binding var selection: CaptionFont

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AdminStyle.Spacing.medium) {
                ForEach(CaptionFont.allCases) { font in
                    chip(for: font)
                }
            }
            .padding(.vertical, AdminStyle.Size.borderWidth)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Caption font")
    }

    private func chip(for font: CaptionFont) -> some View {
        let isSelected = font == selection
        let shape = RoundedRectangle(cornerRadius: Constants.Setup.fieldCornerRadius)
        return Button { selection = font } label: {
            Text(font.displayName)
                .font(Font(font.titleFont(size: AdminStyle.Size.fontChipText)))
                .lineLimit(1)
                .padding(.horizontal, AdminStyle.Spacing.regular)
                .frame(minHeight: Constants.Setup.fieldMinHeight)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(shape.fill(isSelected ? Color.accentColor : Color(.systemBackground)))
                .overlay(shape.strokeBorder(Color.primary.opacity(AdminStyle.Opacity.fieldBorder), lineWidth: AdminStyle.Size.borderWidth))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(font.displayName)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

#Preview("Caption font picker") {
    @Previewable @State var font = CaptionFont.didot
    CaptionFontPicker(selection: $font).padding()
}
