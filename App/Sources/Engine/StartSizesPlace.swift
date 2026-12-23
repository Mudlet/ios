import MudletCore
import SwiftUI

/// Where a game screen's sizes are kept for the profile opened next, and the window they are measured in; none for a
/// screen that is not of a game this app's engine runs
struct StartSizesPlace {
    let keeper: StartSizesKeeper
    let window: String
}

/// A size and the window it was measured in: the same size counts again in another window
struct StartSizesMeasured<Value: Equatable>: Equatable {
    let value: Value
    let window: String
}

extension EnvironmentValues {
    @Entry var startSizes: StartSizesPlace?
}
