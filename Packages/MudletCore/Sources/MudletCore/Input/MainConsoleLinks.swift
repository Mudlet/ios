import Foundation
import Observation

// What Android's ui/ConsoleLinksClient.kt keeps of the main console's links

/// The main console's links: what IEngine.link last said of each. IFrontend.linksChanged names the links whose state
/// changed, or with no ids any of them, after which the lines shown ask about their links again (changes).
@MainActor @Observable
public final class MainConsoleLinks {
    private static let unknown = "unknown"
    // Far more than a screen of lines holds, so a scan of the lines is rare
    private static let pruneAt = 256

    private let engine: any IEngine
    @ObservationIgnored private let beforeFollow: @MainActor () -> Void
    private var links: [Int: ConsoleLink] = [:]

    /// Counts the linksChanged: a line shown asks about its links again each time it changes
    public private(set) var changes = 0

    // The links asked about since the engine last said they may have changed, answered or refused
    @ObservationIgnored private var asked: Set<Int> = []
    // How many links to keep before letting go of those no line holds any more
    @ObservationIgnored private var pruneAbove = pruneAt

    /// beforeFollow runs before a link is followed, as what it runs may read what the player typed
    public init(engine: any IEngine, beforeFollow: @escaping @MainActor () -> Void = {}) {
        self.engine = engine
        self.beforeFollow = beforeFollow
    }

    /// What IEngine.link last said of the link; nil until it is asked, and after the engine said it no longer holds it
    public func info(_ link: Int) -> ConsoleLink? { links[link] }

    /// Asks the engine what the link offers, unless it was asked since it last may have changed; info has it then.
    /// A refusal keeps the last answer, but for a link the engine no longer holds. Neither is the player's to hear: a
    /// link a script let go of, or one that changed as it was tapped, is no fault of theirs.
    public func request(_ link: Int) {
        guard asked.insert(link).inserted else { return }
        engine.whenFree("link \(link)") { [weak self] in self?.ask(link) }
    }

    private func ask(_ link: Int) {
        do {
            links[link] = try engine.link(window: "", id: link)
        } catch {
            if error.reason == Self.unknown {
                links[link] = nil
            }
        }
    }

    /// A tap on the link, or with item, that item picked from its menu: what it runs changes the link, which
    /// linksChanged then says. A refusal is no fault of the player's, as for request, but for one they are to be
    /// told of: whether the link sent nothing, as it sends GMCP and GMCP is off for the connection (UnsentLink).
    public func follow(_ link: Int, item: Int?) -> Bool {
        beforeFollow()
        do {
            try engine.followLink(window: "", id: link, item: item)
            return false
        } catch {
            return error.reason == UnsentLink.reason
        }
    }

    /// What the engine says of ids, or of every link where empty, may have changed: those shown are asked again
    public func linksChanged(_ ids: [Int]) {
        if ids.isEmpty {
            asked.removeAll()
        } else {
            asked.subtract(ids)
        }
        changes += 1
    }

    /// Lets go of the links no line of lines holds, once there are many, as no tap reaches them
    public func prune(to lines: [(text: String, runs: [ColorRun])]) {
        guard links.count + asked.count > pruneAbove else { return }
        var held: Set<Int> = []
        for line in lines {
            held.formUnion(ConsoleLinks.linkSpans(line.runs, length: line.text.utf16.count).map(\.link))
        }
        links = links.filter { held.contains($0.key) }
        asked.formIntersection(held)
        pruneAbove = max(Self.pruneAt, (links.count + asked.count) * 2)
    }
}
