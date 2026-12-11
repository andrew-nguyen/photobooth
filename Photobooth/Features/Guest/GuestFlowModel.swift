import Observation
import UIKit

/// The guest flow state machine. Views read its properties and call its intents; it owns
/// all timing (countdown, freeze, done auto-return, idle reset) through the injected
/// `sleep` and `now`, so it is fully unit-testable.
///
/// Guest contact details live only in `contactInput` / `composeRequest`, in memory, and are
/// cleared whenever the turn ends. They are never persisted or logged.
@MainActor
@Observable
final class GuestFlowModel {
    // MARK: State for views

    private(set) var state: GuestFlowState = .attract
    /// The session the flow runs for (photo count, countdown, event name, album).
    private(set) var session: SessionConfig
    /// Retakes left this turn. Show Retake only while `canRetake` is true.
    private(set) var retakesRemaining = Constants.Guest.retakesPerTurn
    var canRetake: Bool {
        switch state {
        case .review, .choosing: retakesRemaining > 0
        default: false
        }
    }
    /// The carousel strip the guest tapped and is being asked to confirm; nil while browsing.
    private(set) var proposedStripID: String?
    /// Save status for the host-facing banner. A failure stays until dismissed (across turns);
    /// a save only reports success if it is still the latest save.
    private(set) var saveStatus: SaveStatus = .idle
    /// Blocking problem for the guest (e.g. capture failed); show as an alert, then `dismissError()`.
    private(set) var errorMessage: String?
    /// Whether the camera is delivering frames. Start is ignored (and disabled) while false.
    private(set) var isCameraReady = true
    /// Selected segment on the Send screen.
    private(set) var contactKind: ContactKind = .text
    /// The contact entry on the Send screen: typed digits (number pad) or the email field's text.
    var contactInput = ""
    /// Enables the Send button.
    var isContactValid: Bool { dependencies.contactValidator.isValid(contactInput, kind: contactKind) }
    /// Non-nil while a compose sheet should be shown. Present `ComposeSheet` for it.
    private(set) var composeRequest: ComposeRequest?
    /// Plain alert, e.g. "This iPad can't send email right now…"; dismiss with `dismissAlert()`.
    private(set) var alertMessage: String?

    // MARK: Internals

    @ObservationIgnored let dependencies: GuestFlowDependencies
    @ObservationIgnored private(set) var lastInteraction: Date
    /// The running countdown/compose sequence or done timer. Exposed for tests to await.
    @ObservationIgnored private(set) var flowTask: Task<Void, Never>?
    /// The latest save. Exposed for tests to await.
    @ObservationIgnored private(set) var saveTask: Task<Void, Never>?
    /// Identifies the latest save, so a slow earlier save can't overwrite a later one's status.
    @ObservationIgnored private var latestSaveID: UUID?
    /// Composes and saves the default strip for a set the guest left without picking one
    /// (retake, idle reset, session change). Exposed for tests to await.
    @ObservationIgnored private(set) var pendingStripTask: Task<Void, Never>?
    @ObservationIgnored var idleTask: Task<Void, Never>?

    init(session: SessionConfig, dependencies: GuestFlowDependencies) {
        self.session = session
        self.dependencies = dependencies
        self.lastInteraction = dependencies.now()
    }

    // MARK: Intents

    /// Attract → countdown for shot 1. Ignored in other states or while the camera isn't ready.
    func start() {
        guard state == .attract, isCameraReady else { return }
        registerInteraction()
        errorMessage = nil
        retakesRemaining = Constants.Guest.retakesPerTurn
        runCaptureSequence()
    }

    /// Whether the shoot can be cancelled now: only while a countdown is on screen.
    var canCancelShoot: Bool {
        if case .countdown = state { return true }
        return false
    }

    /// Countdown → the start screen. Photos already taken this turn are discarded; nothing is saved.
    func cancelShoot() {
        guard canCancelShoot else { return }
        AppLog.guest.info("Shoot cancelled")
        reset()
    }

    /// Review or the strip carousel → a fresh countdown for the whole set. Allowed once per turn.
    /// A set left on the carousel still gets its strip saved, on the default background.
    func retake() {
        guard canRetake else { return }
        registerInteraction()
        saveDefaultStripIfChoosing()
        retakesRemaining -= 1
        runCaptureSequence()
    }

    /// The guest tapped a strip in the carousel: show it large and ask them to confirm.
    func proposeStrip(backdropID: String) {
        guard case .choosing(let choices) = state,
              choices.options.contains(where: { $0.backdropID == backdropID }) else { return }
        registerInteraction()
        proposedStripID = backdropID
    }

    /// Back from the confirmation to the carousel.
    func cancelProposedStrip() {
        registerInteraction()
        proposedStripID = nil
    }

    /// The guest confirmed the proposed strip.
    func confirmProposedStrip() {
        guard let proposedStripID else { return }
        chooseStrip(backdropID: proposedStripID)
    }

    /// Compose the picked strip full size, save it, go to Send.
    func chooseStrip(backdropID: String) {
        guard case .choosing(let choices) = state,
              choices.options.contains(where: { $0.backdropID == backdropID }) else { return }
        transition(to: .composing)
        flowTask?.cancel()
        flowTask = Task { [weak self] in
            guard let self else { return }
            let set = await self.composeSet(from: choices, backdropID: backdropID)
            self.save(toAlbum: choices.session.albumName) { saver, album in
                try await saver.save(images: [set.strip], toAlbum: album)
            }
            guard !Task.isCancelled else { return }   // Reset meanwhile: the strip is saved, the turn is over.
            self.transition(to: .send(set))
        }
    }

    /// Review → Send screen.
    func chooseSend() {
        guard case .review(let set) = state else { return }
        transition(to: .send(set))
    }

    /// Switches Text / Email on the Send screen.
    func selectContactKind(_ kind: ContactKind) {
        registerInteraction()
        guard kind != contactKind else { return }
        contactKind = kind
        contactInput = ""
    }

    /// A key on the in-app number pad (Text only).
    func pressPhoneKey(_ key: PhonePadKey) {
        registerInteraction()
        guard case .send = state, contactKind == .text else { return }
        contactInput = PhoneEntry.applying(key, to: contactInput)
    }

    /// Send button: validates the input and either sets `composeRequest` (show the sheet) or
    /// sets `alertMessage` when this iPad cannot send that way.
    func submitContact() {
        registerInteraction()
        guard case .send(let set) = state, composeRequest == nil,
              let method = dependencies.contactValidator.contact(from: contactInput, kind: contactKind) else { return }
        if let message = dependencies.composeAvailability.unavailableMessage(for: contactKind) {
            alertMessage = message
            return
        }
        guard let request = ComposeRequest.make(method: method, eventName: session.eventNameSingleLine, attachment: set.stripJPEG)
        else {
            alertMessage = "The photo strip could not be attached. Please tap Skip."
            return
        }
        composeRequest = request
    }

    /// Call when the compose sheet closes. Sent → Done; cancelled → stay on Send; failed → alert.
    func composeFinished(_ outcome: ComposeOutcome) {
        composeRequest = nil
        registerInteraction()
        switch outcome {
        case .sent: finishTurn()
        case .cancelled: break
        case .failed: alertMessage = "The message could not be sent. Try again, choose the other option, or tap Skip."
        }
    }

    /// Skip on the Send screen → Done.
    func skip() {
        guard case .send = state else { return }
        finishTurn()
    }

    func dismissAlert() { alertMessage = nil }
    func dismissError() { errorMessage = nil }
    /// Hides a failed-save banner.
    func dismissSaveBanner() { saveStatus = .idle }

    /// The guest screen reports whether frames are arriving.
    func setCameraReady(_ ready: Bool) { isCameraReady = ready }

    /// Call on any touch on a guest screen.
    func registerInteraction() {
        lastInteraction = dependencies.now()
    }

    /// Back to Attract immediately, cancelling any countdown, and forgetting contact details and
    /// any guest-facing error. The save banner is for the host and stays until dismissed; a set
    /// that was already complete keeps composing and saving in the background, and a set left on
    /// the strip carousel gets its strip saved on the default background.
    func reset() {
        saveDefaultStripIfChoosing()
        flowTask?.cancel()
        flowTask = nil
        composeRequest = nil
        alertMessage = nil
        errorMessage = nil
        contactInput = ""
        contactKind = .text
        retakesRemaining = Constants.Guest.retakesPerTurn
        transition(to: .attract)
    }

    /// Uses a new or edited session from the next turn on; resets the flow.
    func updateSession(_ session: SessionConfig) {
        self.session = session
        reset()
    }

    // MARK: Sequences

    func transition(to next: GuestFlowState) {
        state = next
        proposedStripID = nil
        registerInteraction()
    }

    private func runCaptureSequence() {
        flowTask?.cancel()
        flowTask = Task { [weak self] in
            await self?.captureSet()
        }
    }

    /// Countdown and shot for every photo, then compose, save and review (one background) or the
    /// strip carousel (several). Once every photo is taken the set is always saved, even if the
    /// turn is reset meanwhile; only the move to the next screen is skipped then.
    private func captureSet() async {
        let session = self.session
        // Clamped again here so even a bad session can never make an empty or reversed range.
        let total = session.photoCount.clamped(to: Constants.Session.photoCountRange)
        var photos: [UIImage] = []
        do {
            for shot in 1...total {
                for remaining in stride(from: session.countdownSeconds, through: 1, by: -1) {
                    transition(to: .countdown(shot: shot, total: total, secondsRemaining: remaining))
                    try await dependencies.sleep(Constants.Guest.countdownTick)
                }
                let photo = try await dependencies.capturer.captureStill()
                try Task.checkCancellation()
                photos.append(photo)
                transition(to: .captured(shot: shot, total: total, photo: photo))
                if shot < total {
                    try await dependencies.sleep(Constants.Guest.freezeDuration)
                } else {
                    try? await dependencies.sleep(Constants.Guest.freezeDuration)   // The set is complete either way.
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            AppLog.guest.error("Capture failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = (error as? UserFacingError)?.userMessage ?? "Something went wrong taking your photo. Please try again."
            transition(to: .attract)
            return
        }
        if !Task.isCancelled { transition(to: .composing) }
        if session.backdropIDs.count > 1 {
            await offerStripChoice(photos, session: session)
        } else {
            let set = await composeSet(photos, session: session, backdropID: session.backdropID)
            save(toAlbum: session.albumName) { saver, album in try await saver.save(set, toAlbum: album) }
            guard !Task.isCancelled else { return }
            transition(to: .review(set))
        }
    }

    /// Several backgrounds: save the photos now, then show the strip on each background.
    private func offerStripChoice(_ photos: [UIImage], session: SessionConfig) async {
        save(toAlbum: session.albumName) { saver, album in try await saver.save(images: photos, toAlbum: album) }
        let choices = await composeChoices(photos, session: session)
        guard !Task.isCancelled else {
            saveDefaultStrip(for: choices)   // Reset meanwhile: nobody will pick, so keep the default.
            return
        }
        transition(to: .choosing(choices))
    }

    private func saveDefaultStripIfChoosing() {
        guard case .choosing(let choices) = state else { return }
        saveDefaultStrip(for: choices)
    }

    /// Composes the full-size strip on the session's default background and saves it. Runs on
    /// its own task so a reset or retake never cancels it.
    private func saveDefaultStrip(for choices: StripChoices) {
        pendingStripTask = Task { [weak self] in
            guard let self else { return }
            let set = await self.composeSet(from: choices, backdropID: choices.session.backdropID)
            self.save(toAlbum: choices.session.albumName) { saver, album in
                try await saver.save(images: [set.strip], toAlbum: album)
            }
        }
    }

    /// Runs one save right away. Failure only shows the banner; the guest flow carries on.
    private func save(
        toAlbum album: String,
        _ operation: @escaping (any PhotoLibrarySaver, String) async throws -> Void
    ) {
        let saver = dependencies.photoSaver
        let saveID = UUID()
        latestSaveID = saveID
        if case .failed = saveStatus {} else { saveStatus = .saving }   // Keep an undismissed failure visible.
        saveTask = Task { [weak self] in
            do {
                try await operation(saver, album)
                self?.saveSucceeded(saveID)
            } catch {
                AppLog.guest.error("Saving failed: \(error.localizedDescription, privacy: .public)")
                self?.saveStatus = .failed(message: (error as? UserFacingError)?.userMessage ?? "Photos could not be saved.")
            }
        }
    }

    private func saveSucceeded(_ saveID: UUID) {
        guard saveID == latestSaveID, saveStatus == .saving else { return }
        saveStatus = .saved
    }

    private func finishTurn() {
        composeRequest = nil
        contactInput = ""
        transition(to: .done)
        flowTask?.cancel()
        let sleep = dependencies.sleep
        flowTask = Task { [weak self] in
            do { try await sleep(Constants.Guest.doneDisplayDuration) } catch { return }
            guard let self, self.state == .done else { return }
            self.reset()
        }
    }
}
