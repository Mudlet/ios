import Observation
import SwiftUI

/// The links followed on one screen that sent nothing, as they send GMCP while it is off, which that screen tells the
/// player of. One object for the screen's life rather than an action in the environment, which would be another at
/// each of the screen's updates and draw every line of the console again
@MainActor @Observable
final class UnsentLinks {
    private(set) var count = 0

    func add() { count += 1 }
}

extension EnvironmentValues {
    @Entry var unsentLinks: UnsentLinks?
}
