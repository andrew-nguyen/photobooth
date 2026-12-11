import SwiftUI

/// A large 4-digit PIN keypad: title, entry dots, status message, and 0–9 keys plus delete.
/// Pure presentation; the caller's model decides what a full entry means.
struct PINPadView<Footer: View>: View {
    let title: String
    let subtitle: String
    let enteredCount: Int
    let message: String?
    let isDisabled: Bool
    /// Change this value to shake the dots (e.g. a model's rejection counter).
    let shakeTrigger: Int
    let onDigit: (Int) -> Void
    let onDelete: () -> Void
    /// Shown under the keypad (e.g. Cancel).
    let footer: () -> Footer

    init(title: String, subtitle: String = "", enteredCount: Int, message: String? = nil, isDisabled: Bool = false,
         shakeTrigger: Int = 0, onDigit: @escaping (Int) -> Void, onDelete: @escaping () -> Void,
         @ViewBuilder footer: @escaping () -> Footer) {
        self.title = title
        self.subtitle = subtitle
        self.enteredCount = enteredCount
        self.message = message
        self.isDisabled = isDisabled
        self.shakeTrigger = shakeTrigger
        self.onDigit = onDigit
        self.onDelete = onDelete
        self.footer = footer
    }

    @State private var shake: CGFloat = 0

    var body: some View {
        VStack(spacing: Constants.Setup.sectionSpacing) {
            header
            dots
                .modifier(ShakeEffect(travel: shake))
            statusLine
            keypad
            footer()
        }
        .padding(Constants.Setup.screenPadding)
        .onChange(of: shakeTrigger) { _, _ in
            shake = 0
            withAnimation(.linear(duration: Constants.Admin.shakeDuration)) { shake = 1 }
        }
    }

    private var header: some View {
        VStack(spacing: AdminStyle.Spacing.small) {
            Text(title)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var dots: some View {
        HStack(spacing: Constants.Admin.pinDotSpacing) {
            ForEach(0..<Constants.PIN.length, id: \.self) { index in
                Circle()
                    .strokeBorder(Color.primary, lineWidth: AdminStyle.Size.emphasisBorderWidth)
                    .background(Circle().fill(index < enteredCount ? Color.primary : Color.clear))
                    .frame(width: Constants.Admin.pinDotSize, height: Constants.Admin.pinDotSize)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(enteredCount) of \(Constants.PIN.length) digits entered")
    }

    private var statusLine: some View {
        Text(message ?? " ")
            .font(.headline)
            .foregroundStyle(Color.red)
            .multilineTextAlignment(.center)
            .frame(minHeight: AdminStyle.Size.statusLineMinHeight)
            .accessibilityHidden(message == nil)
    }

    private var keypad: some View {
        Grid(horizontalSpacing: Constants.Admin.pinKeySpacing, verticalSpacing: Constants.Admin.pinKeySpacing) {
            ForEach(0..<3) { row in
                GridRow {
                    ForEach(1...3, id: \.self) { column in
                        digitKey(row * 3 + column)
                    }
                }
            }
            GridRow {
                Color.clear.frame(width: Constants.Admin.pinKeySize, height: Constants.Admin.pinKeySize)
                digitKey(0)
                deleteKey
            }
        }
        .disabled(isDisabled)
        .opacity(isDisabled ? AdminStyle.Opacity.disabled : 1)
    }

    private func digitKey(_ digit: Int) -> some View {
        Button { onDigit(digit) } label: {
            Text("\(digit)")
                .font(.system(.largeTitle, design: .rounded).weight(.medium))
                .frame(width: Constants.Admin.pinKeySize, height: Constants.Admin.pinKeySize)
                .background(Circle().fill(Color(.secondarySystemFill)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(digit)")
    }

    private var deleteKey: some View {
        Button(action: onDelete) {
            Image(systemName: "delete.left")
                .font(.title)
                .frame(width: Constants.Admin.pinKeySize, height: Constants.Admin.pinKeySize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(enteredCount == 0)
        .accessibilityLabel("Delete digit")
    }
}

extension PINPadView where Footer == EmptyView {
    init(title: String, subtitle: String = "", enteredCount: Int, message: String? = nil, isDisabled: Bool = false,
         shakeTrigger: Int = 0, onDigit: @escaping (Int) -> Void, onDelete: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, enteredCount: enteredCount, message: message,
                  isDisabled: isDisabled, shakeTrigger: shakeTrigger, onDigit: onDigit, onDelete: onDelete,
                  footer: { EmptyView() })
    }
}

/// Horizontal shake: `travel` animates 0 → 1 for one shake.
struct ShakeEffect: GeometryEffect {
    var travel: CGFloat

    var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let offset = Constants.Admin.shakeDistance
            * sin(travel * .pi * 2 * Constants.Admin.shakeOscillations) * (1 - travel)
        return ProjectionTransform(CGAffineTransform(translationX: offset, y: 0))
    }
}

#Preview("PIN pad") {
    PINPadView(title: "Enter admin PIN", subtitle: "Hold on…", enteredCount: 2, message: "Wrong PIN. 3 tries left.",
               onDigit: { _ in }, onDelete: {}) {
        Button("Cancel") {}.font(.title3)
    }
}
