import SwiftUI
import UIKit

/// Keeps a list at its end as rows come there, until the player scrolls back, and again once they are at its end. By the
/// list's own view: SwiftUI's `scrollTo` looks for a row's place among those there were, for which UIKit ends the app
/// where some have gone since, and `onScrollPhaseChange` tells of no swipe in a list. `followed(by:)` on its rows finds it.
@MainActor @Observable
final class ListFollower {
    /// Whether the list goes to its end as it grows
    private(set) var follows = true

    @ObservationIgnored private weak var list: UICollectionView?
    @ObservationIgnored private var watches: [NSKeyValueObservation] = []
    @ObservationIgnored private var height: CGFloat = 0
    /// The list's height as it last went to its end
    @ObservationIgnored private var heightGoneTo: CGFloat = 0
    @ObservationIgnored private var offset: CGFloat = 0
    /// The offset at which the list last came to its end, by itself or by the player, nil once they moved back from it
    @ObservationIgnored private var reached: CGFloat?
    /// The app's own scroll, or the list's as it lays out rows
    @ObservationIgnored private var movesItself = false
    /// By when the list has settled after rows went or its room changed
    @ObservationIgnored private var settled = ContinuousClock.now
    @ObservationIgnored private var rowsAreGoing = false
    @ObservationIgnored private var room = CGSize.zero
    @ObservationIgnored private var going: Task<Void, Never>?
    @ObservationIgnored private var resting: Task<Void, Never>?
    @ObservationIgnored private var since = ContinuousClock.now

    /// Within a row: the arrows and VoiceOver go to the last one, not to the list's margin under it
    private static let margin: CGFloat = 60
    /// How far a finger that rests moves the list
    private static let slack: CGFloat = 10

    static var said: [String] = []
    private static func say(_ line: String) {
        let now = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 100)
        said.append(String(format: "%.3f ", now) + line)
        if said.count > 400 { said.removeFirst(100) }
    }

    /// Goes to the end again, as for a list that starts afresh
    func follow() {
        follows = true
        go(after: .zero)
    }

    /// Leaves the list where it is until the player is at its end again
    func stay() {
        follows = false
        reached = nil
    }

    /// Whether a finger is on the list, though it may only rest there
    var isTouched: Bool { list?.isTracking == true }

    /// Before rows go, which moves the list as the player's scroll would
    func rowsGo() {
        rowsAreGoing = true
        // Or until the list is of another height
        settled = .now + .seconds(2)
    }

    /// The list has another room, as in a rotated window or over a notice at the foot
    func roomChanged() {
        settled = .now + .milliseconds(500)
        if follows { go(after: .milliseconds(100)) }
    }

    fileprivate func attach(_ found: UICollectionView) {
        guard found !== list else { return }
        list = found
        since = .now
        height = found.contentSize.height
        offset = found.contentOffset.y
        room = found.bounds.size
        watches = [
            found.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.sized() } },
            found.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.moved() } },
        ]
        if follows { go(after: .zero) }
    }

    /// The offset at the list's end
    private func end(of list: UICollectionView) -> CGFloat {
        let insets = list.adjustedContentInset
        return max(-insets.top, list.contentSize.height + insets.bottom - list.bounds.height)
    }

    private func sized() {
        guard let list, list.contentSize.height != height else { return }
        height = list.contentSize.height
        Self.say("sized \(Int(height)) toTop \(list.scrollsToTop)")
        // Rows of another height than guessed move the list with them, in the same turn
        movesItself = true
        Task { movesItself = false }
        if rowsAreGoing {
            rowsAreGoing = false
            settled = .now + .milliseconds(100)
        }
        // Rows come in a moment before the list goes to them, by when a scroll that the player began meanwhile has moved
        // it. Not as it comes up, while it guesses its rows' heights
        if follows { go(after: since.duration(to: .now) < .milliseconds(500) ? .zero : .milliseconds(100)) }
    }

    private func moved() {
        guard let list else { return }
        if list.bounds.size != room {
            room = list.bounds.size
            roomChanged()
        }
        // Not how far it is pulled past its end, from where it bounces back
        let end = end(of: list)
        let was = offset
        offset = min(end, list.contentOffset.y)
        if abs(offset - was) > 1 {
            Self.say("moved \(Int(was)) to \(Int(offset)) end \(Int(end)) itself \(movesItself) settled \(.now > settled) follows \(follows)")
        }
        let byTouch = list.isTracking || list.isDragging || list.isDecelerating
        // VoiceOver's, a keyboard's and the scroll bar's scrolls, and a tap on the status bar
        let byOther = !movesItself && .now > settled && (offset < was || !follows)
        guard byTouch || byOther else { return }
        if offset >= was, offset >= end - Self.margin {
            reached = offset
        } else if let last = reached, offset < last - Self.slack {
            reached = nil
        }
        if follows { follows = false }
        rest()
    }

    /// Follows again once the list has come to rest where its end was
    private func rest() {
        resting?.cancel()
        resting = Task {
            repeat {
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
            } while list?.isTracking == true || list?.isDecelerating == true
            guard reached != nil else { return }
            follows = true
            if height != heightGoneTo { go(after: .zero) }
        }
    }

    private func go(after wait: Duration) {
        guard going == nil else { return }
        going = Task {
            if wait > .zero { try? await Task.sleep(for: wait) }
            // A finger that rests on a row, as to select its text, is not to lose it
            while list?.isTracking == true { try? await Task.sleep(for: .milliseconds(100)) }
            going = nil
            guard follows, let list else { return }
            heightGoneTo = list.contentSize.height
            Self.say("goes")
            let end = end(of: list)
            let was = movesItself
            movesItself = true
            list.setContentOffset(CGPoint(x: list.contentOffset.x, y: end), animated: false)
            movesItself = was
            offset = end
            reached = end
        }
    }
}

extension View {
    /// On a list's rows: the list is the follower's
    func followed(by follower: ListFollower) -> some View {
        background(ListProbe(follower: follower).accessibilityHidden(true))
    }
}

private struct ListProbe: UIViewRepresentable {
    let follower: ListFollower

    final class Probe: UIView {
        var follower: ListFollower?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var next = superview
            while let view = next, !(view is UICollectionView) { next = view.superview }
            if let list = next as? UICollectionView { follower?.attach(list) }
        }
    }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.follower = follower
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) { probe.follower = follower }
}
