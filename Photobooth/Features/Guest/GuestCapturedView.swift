import AudioToolbox
import SwiftUI

/// The moment after a shot: white flash, shutter sound and haptic, then the captured photo
/// frozen on screen (the model holds this state for `Constants.Guest.freezeDuration`).
/// Give it a new identity per shot so the flash replays.
struct GuestCapturedView: View {
    let photo: UIImage
    let shot: Int
    let total: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var titleSize = GuestStyle.TypeScale.title
    @State private var flashOpacity: Double = 1
    @State private var photoScale: CGFloat = GuestStyle.Motion.freezeStartScale
    @State private var didFire = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Image(uiImage: photo)
                .resizable()
                .scaledToFit()
                .scaleEffect(photoScale)
                .ignoresSafeArea()
                .accessibilityLabel(GuestCopy.frozenPhotoLabel)
            VStack {
                Text(GuestCopy.photoProgress(shot: shot, total: total))
                    .font(.guest(titleSize, weight: .heavy))
                    .foregroundStyle(.white)
                    .guestPanel()
                Spacer()
            }
            .padding(.top, GuestStyle.Layout.reservedCorner)
            .padding(GuestStyle.Layout.screenPadding)
            GuestStyle.Palette.flash
                .opacity(flashOpacity * (reduceMotion ? GuestStyle.Motion.reducedFlashOpacity : 1))
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: didFire)
        .onAppear(perform: fire)
    }

    private func fire() {
        guard !didFire else { return }
        didFire = true
        AudioServicesPlaySystemSound(GuestStyle.Sound.shutter)
        withAnimation(GuestStyle.Motion.flashFade) { flashOpacity = 0 }
        withAnimation(GuestStyle.Motion.freezeSettle) { photoScale = 1 }
    }
}

#Preview("Captured", traits: .portrait) {
    GuestCapturedView(
        photo: FakePhotoCapturer.solidImage(size: CGSize(width: 300, height: 400), color: .systemPink),
        shot: 2, total: 3)
}
