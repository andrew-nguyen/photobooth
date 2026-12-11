import SwiftUI

/// The band across the top of Setup: the plain live camera (exactly what guests see), the strip
/// preview on the chosen background, and a plain summary of what guests will get.
struct PreviewBand: View {
    let model: SetupModel
    let camera: SetupCamera
    let onAllowCamera: () -> Void

    @Environment(AppServices.self) private var services
    @State private var showsFullStrip = false

    var body: some View {
        HStack(alignment: .top, spacing: Constants.Setup.sectionSpacing) {
            livePreview
                .aspectRatio(Constants.Compositing.photoAspectRatio, contentMode: .fit)
            Button { showsFullStrip = true } label: { stripPreview() }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the strip full screen")
                .frame(maxWidth: .infinity)
            summary
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Constants.Setup.cardPadding)
        .background(Color(.secondarySystemBackground))
        .fullScreenCover(isPresented: $showsFullStrip) {
            StripZoomView { stripPreview(maxPixelSize: Constants.Setup.stripZoomMaxPixelSize) }
        }
    }

    private func stripPreview(maxPixelSize: CGFloat = Constants.Setup.stripPreviewMaxPixelSize) -> StripPreviewView {
        StripPreviewView(
            input: stripInput,
            backdropURL: services.backdropLibrary.imageURL(for: model.backdropID),
            composer: services.stripComposer,
            maxPixelSize: maxPixelSize)
    }

    private var stripInput: StripPreviewInput {
        StripPreviewInput(eventName: model.eventName, date: model.eventDate,
                          photoCount: model.photoCount, backdropID: model.backdropID,
                          font: model.captionFont, fit: model.selectedBackdrop?.fit ?? .fill)
    }

    @ViewBuilder private var livePreview: some View {
        let shape = RoundedRectangle(cornerRadius: Constants.Setup.previewCornerRadius)
        Group {
            if camera.showsLivePreview {
                LivePreviewView(provider: camera.preview, compositor: services.compositor)
                    .accessibilityLabel("Live camera preview")
            } else {
                cameraPlaceholder
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(AdminStyle.Opacity.hairline)))
    }

    private var cameraPlaceholder: some View {
        let permission = camera.permission
        return VStack(spacing: AdminStyle.Spacing.medium) {
            Image(systemName: "camera.fill")
                .font(.largeTitle)
                .accessibilityHidden(true)
            Text(camera.problem ?? permission?.userMessage ?? "Checking the camera…")
                .font(.callout)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(AdminStyle.Text.minimumScaleFactor)
            if permission == .notDetermined || permission == .denied {
                Button(permission == .denied ? "Open Settings" : "Allow Camera", action: onAllowCamera)
                    .buttonStyle(.borderedProminent)
            }
        }
        .foregroundStyle(.white)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    private var backgroundSummary: String {
        let count = model.backdropIDs.count
        guard count > 1 else { return "Strip background: \(model.selectedBackdrop?.name ?? "none")" }
        return "A choice of \(count) strip backgrounds"
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: AdminStyle.Spacing.medium) {
            Text("Guests will get")
                .font(.headline)
                .foregroundStyle(.secondary)
            Label(backgroundSummary, systemImage: "photo")
            Label("\(model.photoCount) \(model.photoCount == 1 ? "photo" : "photos") per strip",
                  systemImage: "square.stack")
            Label("\(model.countdownSeconds)-second countdown", systemImage: "timer")
            Label(model.albumName.trimmed.isEmpty ? "No album yet" : "Saved to “\(model.albumName.trimmed)”",
                  systemImage: "rectangle.stack.badge.plus")
        }
        .font(.body)
        .lineLimit(AdminStyle.Text.summaryLineLimit)
        .minimumScaleFactor(AdminStyle.Text.minimumScaleFactor)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Preview band", traits: .portrait) {
    let services = AppServices.fakes()
    let model = SetupModel(dependencies: .live(services))
    model.setEventName("Maya’s 30th")
    return PreviewBand(model: model, camera: SetupCamera(services: services), onAllowCamera: {})
        .frame(height: 360)
        .environment(services)
}
