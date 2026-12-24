import Foundation

private final class RefreshState: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var sourceURL: String?

    func begin(source: String) -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        if sourceURL != source {
            generation += 1
            sourceURL = source
        }
        return generation
    }

    func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        generation += 1
        sourceURL = nil
    }

    func isCurrent(_ token: UInt64, source: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == token && sourceURL == source
    }
}

enum RefreshCoordinator {
    private static let state = RefreshState()

    static func begin(source: String) -> UInt64 {
        state.begin(source: source)
    }

    static func invalidate() {
        state.invalidate()
    }

    static func isCurrent(_ token: UInt64, source: String) -> Bool {
        state.isCurrent(token, source: source)
    }
}
