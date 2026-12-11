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
}
