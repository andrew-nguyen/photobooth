import SwiftUI

/// Title row: Back to Guests (mid-event), the title, the Recent sessions menu, and the settings menu.
struct SetupHeader: View {
    let model: SetupModel
    let onBackToGuests: (() -> Void)?
    let onChangePIN: () -> Void
    let onEndSession: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: AdminStyle.Spacing.regular) {
            if let onBackToGuests {
                Button(action: onBackToGuests) {
                    Label("Back to Guests", systemImage: "chevron.backward")
                        .frame(minHeight: Constants.Setup.chipMinHeight)
                }
                .accessibilityLabel("Back to Guests")
                .accessibilityHint("Leaves settings without saving changes")
            }
            VStack(alignment: .leading, spacing: AdminStyle.Spacing.hairline) {
                Text(model.isEditingRunningSession ? "Edit Session" : "New Session")
                    .font(.largeTitle.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(AdminStyle.Text.minimumScaleFactor)
                    .accessibilityAddTraits(.isHeader)
                if model.isEditingRunningSession {
                    Text("Guests are paused while you’re here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: AdminStyle.Spacing.small)
            RecentSessionsMenu(sessions: model.recentSessions, onSelect: model.loadRecent)
            settingsMenu
        }
        // At the largest text sizes the buttons keep only their icons so the title still fits.
        .labelStyle(AdaptiveLabelStyle(iconOnly: typeSize.isAccessibilitySize))
        .font(.body.weight(.semibold))
        .padding(.horizontal, Constants.Setup.screenPadding)
        .padding(.vertical, AdminStyle.Spacing.medium)
    }

    private var settingsMenu: some View {
        Menu {
            Button("Change PIN", systemImage: "lock.rotation", action: onChangePIN)
            if model.isEditingRunningSession {
                Button("End Session…", systemImage: "stop.circle", role: .destructive, action: onEndSession)
            }
        } label: {
            Image(systemName: "gearshape")
                .font(.title2)
                .frame(width: Constants.Setup.fieldMinHeight, height: Constants.Setup.fieldMinHeight)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Settings")
    }
}

/// Lists recent setups (newest first); choosing one loads a copy with today's date.
struct RecentSessionsMenu: View {
    let sessions: [SessionConfig]
    let onSelect: (SessionConfig) -> Void

    var body: some View {
        Menu {
            if sessions.isEmpty {
                Text("No recent sessions yet")
            } else {
                Section("Load a copy with today’s date") {
                    ForEach(sessions) { session in
                        Button { onSelect(session) } label: {
                            Text(session.eventName)
                            Text(session.eventDate.formatted(date: .abbreviated, time: .omitted)
                                 + " · \(session.photoCount) photos")
                        }
                    }
                }
            }
        } label: {
            Label("Recent", systemImage: "clock.arrow.circlepath")
                .frame(minHeight: Constants.Setup.chipMinHeight)
        }
        .accessibilityLabel("Recent sessions")
        .accessibilityHint("Loads a past setup to tweak")
    }
}

/// Title and icon normally; icon only when space is tight (VoiceOver still reads the title).
struct AdaptiveLabelStyle: LabelStyle {
    let iconOnly: Bool

    func makeBody(configuration: Configuration) -> some View {
        if iconOnly {
            Label(configuration).labelStyle(.iconOnly)
        } else {
            Label(configuration).labelStyle(.titleAndIcon)
        }
    }
}

#Preview("Header, editing", traits: .portrait) {
    let session = SessionConfig(eventName: "Gala", albumName: "Gala", backdropID: Constants.Backdrops.fallbackID)
    let services = AppServices.fakes(session: session)
    SetupHeader(model: SetupModel(dependencies: .live(services), editing: session),
                onBackToGuests: {}, onChangePIN: {}, onEndSession: {})
}
