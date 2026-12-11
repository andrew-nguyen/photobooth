import Foundation
import Observation

/// Creating the admin PIN on first launch (enter twice), or changing it (current, new, confirm).
@MainActor
@Observable
final class PINSetupModel {
    enum Purpose: Equatable {
        case create
        case change
    }

    enum Step: Equatable {
        case current
        case new
        case confirm
        case done
    }

    let purpose: Purpose
    private(set) var step: Step
    private(set) var entry = ""
    private(set) var shakeCount = 0
    /// Plain-language problem from the last attempt (mismatch, wrong current PIN, storage failure).
    private(set) var message: String?

    @ObservationIgnored private let pinStore: any PINStore
    @ObservationIgnored private let pinLength: Int
    @ObservationIgnored private var currentPIN = ""
    @ObservationIgnored private var newPIN = ""
    /// Called synchronously right after the PIN is stored, in the same update that changes the
    /// store's state, so a router can move on before this screen is torn down.
    @ObservationIgnored private let onSaved: (() -> Void)?

    init(purpose: Purpose, pinStore: any PINStore, pinLength: Int = Constants.PIN.length,
         onSaved: (() -> Void)? = nil) {
        self.purpose = purpose
        self.pinStore = pinStore
        self.pinLength = pinLength
        self.onSaved = onSaved
        self.step = purpose == .change ? .current : .new
    }

    var title: String {
        switch step {
        case .current: "Enter your current PIN"
        case .new: purpose == .create ? "Create an admin PIN" : "Enter a new PIN"
        case .confirm: "Enter the PIN again"
        case .done: purpose == .create ? "PIN created" : "PIN changed"
        }
    }

    var subtitle: String {
        switch step {
        case .current: "Confirm it's you before choosing a new PIN."
        case .new: "\(pinLength) digits. You'll need it to change settings or end a session."
        case .confirm: "Just to make sure."
        case .done: ""
        }
    }

    func deleteLast() {
        guard !entry.isEmpty else { return }
        entry.removeLast()
    }

    /// Adds a digit and advances when the entry is complete.
    func enter(digit: Int) {
        guard step != .done, (0...9).contains(digit), entry.count < pinLength else { return }
        entry.append(String(digit))
        guard entry.count == pinLength else { return }
        let value = entry
        entry = ""
        advance(with: value)
    }

    /// Back to the first step (e.g. after a mismatch the admin wants to start over).
    func startOver() {
        entry = ""
        newPIN = ""
        currentPIN = ""
        message = nil
        step = purpose == .change ? .current : .new
    }

    private func advance(with value: String) {
        switch step {
        case .current: checkCurrent(value)
        case .new:
            newPIN = value
            message = nil
            step = .confirm
        case .confirm: confirm(value)
        case .done: break
        }
    }

    private func checkCurrent(_ value: String) {
        do {
            if try pinStore.verify(value) {
                currentPIN = value
                message = nil
                step = .new
            } else {
                fail("That's not the current PIN. Try again.")
            }
        } catch {
            fail(Self.message(for: error))
        }
    }

    private func confirm(_ value: String) {
        guard value == newPIN else {
            newPIN = ""
            step = .new
            fail("The PINs didn't match. Enter a new PIN again.")
            return
        }
        do {
            switch purpose {
            case .create: try pinStore.setPIN(value)
            case .change: try pinStore.changePIN(current: currentPIN, new: value)
            }
            currentPIN = ""
            newPIN = ""
            message = nil
            step = .done
            onSaved?()
        } catch {
            AppLog.pin.error("Saving PIN failed: \(error.localizedDescription, privacy: .public)")
            startOver()
            fail(Self.message(for: error))
        }
    }

    private func fail(_ text: String) {
        message = text
        shakeCount += 1
    }

    private static func message(for error: Error) -> String {
        (error as? UserFacingError)?.userMessage ?? "The PIN could not be saved on this iPad. Please try again."
    }
}
