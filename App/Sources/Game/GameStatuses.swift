import Observation

/// What the engine last said of a game by each name, nil for what it has not. Each is observed by itself: some, as the
/// lag, change with every prompt, and a view that shows the colours is not to be made again for them.
@MainActor
final class GameStatuses {
    @MainActor @Observable
    fileprivate final class Status {
        var value: String?
    }

    /// Those said, and those asked for, to be told of once they are
    private var statuses: [String: Status] = [:]

    subscript(name: String) -> String? {
        get { status(name).value }
        set {
            let status = status(name)
            if status.value != newValue { status.value = newValue }
        }
    }

    private func status(_ name: String) -> Status {
        if let status = statuses[name] { return status }
        let status = Status()
        statuses[name] = status
        return status
    }
}
