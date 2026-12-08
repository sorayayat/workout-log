@MainActor
public final class DraftAutosave {
    private var pending: Task<Void, Never>?

    public init() {}

    public func schedule(_ save: @escaping @MainActor () -> Void) {
        cancel()
        pending = Task {
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard !Task.isCancelled else { return }
            save()
        }
    }

    public func cancel() {
        pending?.cancel()
        pending = nil
    }
}
