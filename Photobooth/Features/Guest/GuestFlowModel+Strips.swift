import UIKit

/// Strip composition for the guest flow. All of it runs off the main actor and is never
/// cancelled by a reset, so a finished set of photos always ends up with a strip.
extension GuestFlowModel {
    /// The full-size strip (and its JPEG) for `photos` on one background.
    func composeSet(_ photos: [UIImage], session: SessionConfig, backdropID: String, id: UUID = UUID()) async -> CapturedSet {
        let composer = dependencies.stripComposer
        let artwork = stripArtwork(backdropID)
        let (strip, jpeg) = await Task.detached(priority: .userInitiated) {
            let strip = composer.compose(
                photos: photos, eventName: session.eventName, date: session.eventDate,
                font: session.captionFont, artwork: artwork, scale: 1)
            return (strip, ComposeRequest.encodeStrip(strip))
        }.value
        return CapturedSet(id: id, photos: photos, strip: strip, stripJPEG: jpeg, createdAt: dependencies.now())
    }

    /// The full-size strip for a set the guest was choosing a background for.
    func composeSet(from choices: StripChoices, backdropID: String) async -> CapturedSet {
        await composeSet(choices.photos, session: choices.session, backdropID: backdropID, id: choices.id)
    }

    /// A small strip on every session background, in order, for the carousel. One at a time, so
    /// only one full-size background image is in memory at once.
    func composeChoices(_ photos: [UIImage], session: SessionConfig) async -> StripChoices {
        let composer = dependencies.stripComposer
        var options: [StripOption] = []
        for backdropID in session.backdropIDs {
            let artwork = stripArtwork(backdropID)
            let preview = await Task.detached(priority: .userInitiated) {
                composer.compose(
                    photos: photos, eventName: session.eventName, date: session.eventDate,
                    font: session.captionFont, artwork: artwork, scale: Constants.Strip.previewScale)
            }.value
            options.append(StripOption(backdropID: backdropID, preview: preview))
        }
        return StripChoices(photos: photos, options: options, session: session, createdAt: dependencies.now())
    }

    private func stripArtwork(_ backdropID: String) -> StripArtwork? {
        guard let image = dependencies.stripBackground(backdropID) else {
            AppLog.guest.error("Strip background unavailable; using the built-in gradient")
            return nil
        }
        return StripArtwork(image: image, fit: dependencies.stripBackgroundFit(backdropID))
    }
}
