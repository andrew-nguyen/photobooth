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
        guard case .review = state else { return false }
        return retakesRemaining > 0
    }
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
    @ObservationIgnored private var idleTask: Task<Void, Never>?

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

    /// Review → a fresh countdown for the whole set. Allowed once per turn.
    func retake() {
        guard case .review = state, retakesRemaining > 0 else { return }
        registerInteraction()
        retakesRemaining -= 1
        runCaptureSequence()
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
        guard let request = ComposeRequest.make(method: method, eventName: session.eventName, attachment: set.stripJPEG)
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
    /// that was already complete keeps composing and saving in the background.
    func reset() {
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

    // MARK: Idle reset

    /// Starts a loop that calls `checkIdle()` every second. Call when the guest UI appears.
    /// The loop ends on `stopIdleMonitoring()` or as soon as this model is gone.
    func startIdleMonitoring() {
        guard idleTask == nil else { return }
        let sleep = dependencies.sleep
        idleTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await sleep(Constants.Guest.idleCheckInterval) } catch { return }
                guard let self else { return }
                self.checkIdle()
            }
        }
    }

    /// Stops the idle loop. Call when the guest UI disappears (e.g. admin opens).
    func stopIdleMonitoring() {
        idleTask?.cancel()
        idleTask = nil
    }

    // MARK: Sequences

    private func transition(to next: GuestFlowState) {
        state = next
        registerInteraction()
    }

    private func runCaptureSequence() {
        flowTask?.cancel()
        flowTask = Task { [weak self] in
            await self?.captureSet()
        }
    }

    /// Countdown and shot for every photo, then compose, review and save. Once every photo is taken
    /// the set is always composed and saved, even if the turn is reset meanwhile; only the move to
    /// Review is skipped then.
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
        let set = await composeSet(photos, session: session)
        save(set, toAlbum: session.albumName)
        guard !Task.isCancelled else { return }
        transition(to: .review(set))
    }

    /// Builds the strip (on the session's background) and its JPEG off the main actor. Not cancelled by a reset.
    private func composeSet(_ photos: [UIImage], session: SessionConfig) async -> CapturedSet {
        let composer = dependencies.stripComposer
        let name = session.eventName
        let date = session.eventDate
        let background = dependencies.stripBackground(session.backdropID)
        if background == nil { AppLog.guest.error("Strip background unavailable; using the built-in gradient") }
        let (strip, jpeg) = await Task.detached(priority: .userInitiated) {
            let strip = composer.compose(photos: photos, eventName: name, date: date, background: background)
            return (strip, ComposeRequest.encodeStrip(strip))
        }.value
        return CapturedSet(photos: photos, strip: strip, stripJPEG: jpeg, createdAt: dependencies.now())
    }

    /// Saves every photo and the strip right away, sent or not. Failure only shows the banner.
    private func save(_ set: CapturedSet, toAlbum album: String) {
        let saver = dependencies.photoSaver
        let saveID = UUID()
        latestSaveID = saveID
        if case .failed = saveStatus {} else { saveStatus = .saving }   // Keep an undismissed failure visible.
        saveTask = Task { [weak self] in
            do {
                try await saver.save(set, toAlbum: album)
                self?.saveSucceeded(saveID)
            } catch {
                AppLog.guest.error("Saving set failed: \(error.localizedDescription, privacy: .public)")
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
