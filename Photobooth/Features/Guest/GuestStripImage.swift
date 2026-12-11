import SwiftUI

/// The finished strip, aspect-fitted into whatever space it is given so the whole strip is
/// always visible (no scrolling), with a soft shadow to lift it off the background.
struct GuestStripImage: View {
    let strip: UIImage

    var body: some View {
        Image(uiImage: strip)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: GuestStyle.Layout.stripCornerRadius, style: .continuous))
            .shadow(color: GuestStyle.Palette.shadow, radius: GuestStyle.Layout.stripShadowRadius)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(GuestCopy.stripLabel)
            .accessibilityAddTraits(.isImage)
    }
}

extension GuestStripImage {
    /// A strip with the real layout for previews.
    static func previewStrip(photoCount: Int = Constants.Session.defaultPhotoCount) -> UIImage {
        StripComposer().compose(
            photos: previewPhotos(count: photoCount), eventName: "Maya's 30th Birthday", date: Date(), background: nil)
    }

    /// Solid-colour stand-ins for a guest's photos, for previews.
    static func previewPhotos(count: Int = Constants.Session.defaultPhotoCount) -> [UIImage] {
        let colors: [UIColor] = [.systemPink, .systemTeal, .systemOrange, .systemPurple, .systemGreen, .systemBlue]
        return (0..<count).map { index in
            FakePhotoCapturer.solidImage(
                size: CGSize(width: Constants.Strip.frameWidth,
                             height: Constants.Strip.frameWidth / Constants.Compositing.photoAspectRatio),
                color: colors[index % colors.count])
        }
    }
}
