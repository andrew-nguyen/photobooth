import Foundation

extension GuestFlowModel {
    /// Whether the idle timeout applies now: not on Attract, not while a countdown runs or a compose sheet is open.
    var isIdleResetEligible: Bool {
        state != .attract && !state.isCapturing && composeRequest == nil
    }

    /// Resets to Attract if the guest has been idle for `Constants.Guest.idleTimeout`. Returns whether it did.
    @discardableResult
    func checkIdle() -> Bool {
        guard isIdleResetEligible,
              dependencies.now().timeIntervalSince(lastInteraction) >= Constants.Guest.idleTimeout else { return false }
        AppLog.guest.info("Idle timeout; returning to attract")
        reset()
        return true
    }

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
}
