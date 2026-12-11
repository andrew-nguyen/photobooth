import SwiftUI

/// The invisible admin hot zone: an 88×88 pt square in the top-left corner. Holding it for
/// `Constants.Admin.holdDuration` seconds calls `onTrigger`. It covers only its own square,
/// draws nothing, and is hidden from VoiceOver so guests never discover it.
///
/// Gesture layering: `adminHotZone` puts the square in an *overlay* of the guest flow, not inside
/// it. Touches in the square hit the overlay first and never reach `GuestFlowView`'s whole-screen
/// simultaneous drag gesture (that gesture lives in the guest view's own subtree), so the long press
/// can't be cancelled by it. Touches anywhere else miss the square and reach the guest controls as usual.
/// The guest layout keeps this corner free (`GuestStyle.Layout.reservedCorner`).
struct AdminHotZone: View {
    /// Called when a press starts or ends (lets the guest flow count it as activity).
    var onPress: () -> Void = {}
    let onTrigger: () -> Void

    var body: some View {
        Color.clear
            .frame(width: Constants.Admin.hotZoneSize, height: Constants.Admin.hotZoneSize)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: Constants.Admin.holdDuration,
                                maximumDistance: Constants.Admin.holdMovementTolerance,
                                perform: onTrigger,
                                onPressingChanged: { _ in onPress() })
            .accessibilityHidden(true)
    }
}

extension View {
    /// Overlays the admin hot zone in the top-left corner (edge to edge, ignoring safe areas).
    func adminHotZone(onPress: @escaping () -> Void = {}, onTrigger: @escaping () -> Void) -> some View {
        overlay(alignment: .topLeading) {
            AdminHotZone(onPress: onPress, onTrigger: onTrigger)
                .ignoresSafeArea()
        }
    }
}

#Preview("Hot zone over the guest flow", traits: .portrait) {
    let services = AppServices.fakes()
    let session = SessionConfig(eventName: "Maya’s 30th", albumName: "Maya’s 30th",
                                backdropID: Constants.Backdrops.fallbackID)
    GuestFlowView(model: services.makeGuestFlowModel(session: session))
        .adminHotZone(onTrigger: {})
        .environment(services)
}
