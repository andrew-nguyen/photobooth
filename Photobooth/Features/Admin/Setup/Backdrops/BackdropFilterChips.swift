import SwiftUI

/// `All / Holidays / Birthday / Anniversary / Mine` chips; scrolls sideways at large text sizes.
struct BackdropFilterChips: View {
    @Binding var selection: BackdropFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AdminStyle.Spacing.medium) {
                ForEach(BackdropFilter.allCases) { filter in
                    chip(filter)
                }
            }
            .padding(.vertical, AdminStyle.Spacing.hairline)
        }
    }

    private func chip(_ filter: BackdropFilter) -> some View {
        let isSelected = filter == selection
        return Button {
            selection = filter
        } label: {
            Text(filter.title)
                .font(.body.weight(isSelected ? .semibold : .regular))
                .padding(.horizontal, AdminStyle.Spacing.chipHorizontal)
                .frame(minHeight: Constants.Setup.chipMinHeight)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(Capsule().fill(isSelected ? Color.accentColor : Color(.tertiarySystemFill)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint("Shows \(filter == .all ? "all" : filter.title.lowercased()) backgrounds")
    }
}

#Preview("Filter chips") {
    @Previewable @State var filter = BackdropFilter.all
    BackdropFilterChips(selection: $filter).padding()
}
