import Foundation

/// Runs async operations strictly one after another, in call order, even though each one awaits.
///
/// An actor alone isn't enough: it is re-entrant at every `await`, so two saves could interleave
/// inside `performChanges`. Each operation here waits for the previous one to finish first.
actor SerialOperationQueue {
    private var tail: Task<Void, Never>?

    /// Runs `operation` after every previously submitted operation has finished, and returns its result.
    func run<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        let previous = tail
        let task = Task<T, Error> {
            await previous?.value
            return try await operation()
        }
        tail = Task { _ = await task.result }
        return try await task.value
    }
}
