import SwiftUI

/// A 3:4 backdrop thumbnail that loads off the main thread, with a soft placeholder meanwhile.
struct BackdropThumbnailView: View {
    let backdropID: String
    let url: URL?
    var loader: BackdropThumbnailLoader = .shared

    @State private var image: UIImage?

    var body: some View {
        Color(.tertiarySystemFill)
            .aspectRatio(Constants.Compositing.photoAspectRatio, contentMode: .fit)
            .overlay {
                if let shown = image ?? loader.cached(id: backdropID) {
                    Image(uiImage: shown)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    ProgressView()
                }
            }
            .clipped()
            .task(id: backdropID) {
                let loaded = await loader.thumbnail(id: backdropID, url: url)
                withAnimation(AdminStyle.Motion.thumbnailFade) { image = loaded }
            }
    }
}
