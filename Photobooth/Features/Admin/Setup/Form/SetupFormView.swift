import SwiftUI

/// The editable part of Setup: event details, photo settings, the caption font, and the strip backgrounds.
struct SetupFormView: View {
    @Bindable var model: SetupModel
    var focus: FocusState<SetupField?>.Binding

    var body: some View {
        VStack(spacing: Constants.Setup.sectionSpacing) {
            if let notice = model.notice {
                NoticeBanner(message: notice) { model.notice = nil }
            }
            eventCard
            photosCard
            SetupCard(title: "Strip lettering", systemImage: "textformat") {
                Text("The font for the event name and date on every strip.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                CaptionFontPicker(selection: $model.captionFont)
            }
            SetupCard(title: "Strip backgrounds", systemImage: "photo.on.rectangle.angled") {
                Text("Tap every background guests may choose from. After their photos, guests pick the strip they like; number 1 is used if they don't. The camera itself always shows the real room.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let error = model.error(for: .backdrop) { InlineError(message: error) }
                BackdropPickerView(model: model)
            }
            .id(SetupField.backdrop)
        }
    }

    private var eventCard: some View {
        SetupCard(title: "Event", systemImage: "sparkles") {
            SetupTextField(
                label: "Event name",
                placeholder: "e.g. Maya’s 30th Birthday",
                text: Binding(get: { model.eventName }, set: model.setEventName),
                caption: "Printed on every strip. Press Return for a second or third line.",
                error: model.error(for: .eventName),
                lineLimit: Constants.Strip.maxTitleLines)
            .focused(focus, equals: .eventName)
            .id(SetupField.eventName)

            DatePicker("Date", selection: $model.eventDate, displayedComponents: .date)
                .font(.headline)
                .frame(minHeight: Constants.Setup.fieldMinHeight)

            SetupTextField(
                label: "Photos album",
                placeholder: "Album name in Photos",
                text: Binding(get: { model.albumName }, set: model.setAlbumName),
                caption: model.isAlbumNameCustom ? "Custom album name." : "Matches the event name.",
                error: model.error(for: .albumName)
            ) {
                if model.isAlbumNameCustom {
                    Button("Use event name", action: model.resetAlbumName)
                        .font(.callout.weight(.semibold))
                        .frame(minHeight: Constants.Setup.chipMinHeight)
                }
            }
            .focused(focus, equals: .albumName)
            .submitLabel(.done)
            .onSubmit { focus.wrappedValue = nil }
            .id(SetupField.albumName)
        }
    }

    private var photosCard: some View {
        SetupCard(title: "Photos", systemImage: "camera") {
            LargeStepper(
                label: "Photos per strip",
                value: model.photoCount,
                range: Constants.Session.photoCountRange,
                format: { "\($0)" },
                onChange: model.setPhotoCount)
            Divider()
            LargeStepper(
                label: "Countdown",
                value: model.countdownSeconds,
                range: Constants.Session.countdownRange,
                format: { "\($0) s" },
                onChange: model.setCountdownSeconds)
        }
    }
}

/// A dismissible information banner.
struct NoticeBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: AdminStyle.Spacing.medium) {
            Image(systemName: "info.circle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            Text(message).font(.callout)
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark").frame(width: AdminStyle.Size.minimumHitArea, height: AdminStyle.Size.minimumHitArea)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, AdminStyle.Spacing.regular)
        .background(RoundedRectangle(cornerRadius: Constants.Setup.fieldCornerRadius).fill(Color.orange.opacity(AdminStyle.Opacity.noticeFill)))
    }
}
