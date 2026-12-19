import Foundation

/// A public test build's check for a newer one: at most once a day, and only while wanted, it asks for the `ptb`
/// pre-release's notes, as GitHub's API gives them, and offers a versionCode above installedVersion until the player
/// dismisses that one. The app gives it a Store and what fetches the answer; nothing here touches the network.
@MainActor
public final class PtbUpdateCheck {
    /// What the check keeps between runs, under Android's names: lastCheckKey, newestVersionKey and
    /// dismissedVersionKey.
    @MainActor
    public protocol Store: AnyObject {
        /// When it last asked GitHub, in milliseconds since 1970; 0 for never.
        var lastCheckMs: Int64 { get set }
        /// The highest versionCode GitHub has given; 0 for none.
        var newestVersion: Int64 { get set }
        /// The versionCode whose notice the player dismissed; 0 for none.
        var dismissedVersion: Int64 { get set }
    }

    /// What runNow found.
    public enum Answer: Sendable, Hashable {
        /// GitHub's newest test build is this copy's, or older.
        case newest
        /// GitHub has version, above this copy's.
        case newer(version: Int64)
        /// No answer, or one with no versionCode.
        case failed
    }

    public static let dayMs: Int64 = 24 * 60 * 60 * 1000

    /// The most of GitHub's answer to read; a few kilobytes is usual.
    public static let maxAnswerBytes = 1 << 20

    nonisolated public static let lastCheckKey = "ptbLastCheck"
    nonisolated public static let newestVersionKey = "ptbNewestVersion"
    nonisolated public static let dismissedVersionKey = "ptbDismissedVersion"

    private let store: any Store
    private let installedVersion: Int64
    private let nowMs: () -> Int64
    private let wanted: () -> Bool

    public init(store: any Store, installedVersion: Int64, nowMs: @escaping () -> Int64, wanted: @escaping () -> Bool = { true }) {
        self.store = store
        self.installedVersion = installedVersion
        self.nowMs = nowMs
        self.wanted = wanted
    }

    /// Whether it is wanted and a day has passed since it last asked, or the clock has been set back to before then.
    public func due() -> Bool {
        if !wanted() { return false }
        let last = store.lastCheckMs
        let now = nowMs()
        return last == 0 || now - last >= Self.dayMs || now < last
    }

    /// Asks fetch for GitHub's answer if due, and gives the versionCode in it, or nil when it did not ask or the answer
    /// had none. The time is kept before it asks, so a failed or odd answer is not asked again until the next day
    /// either, nor is it asked again while the first ask waits.
    public func runIfDue(_ fetch: () async -> String?) async -> Int64? {
        due() ? await ask(fetch) : nil
    }

    /// Asks fetch at once, as the player asked to, whether or not it is due or wanted; the next daily check counts from
    /// now.
    public func runNow(_ fetch: () async -> String?) async -> Answer {
        guard let version = await ask(fetch) else { return .failed }
        return version > installedVersion ? .newer(version: version) : .newest
    }

    private func ask(_ fetch: () async -> String?) async -> Int64? {
        store.lastCheckMs = nowMs()
        guard let answer = await fetch(), let version = Self.versionCode(answer) else { return nil }
        if version > store.newestVersion { store.newestVersion = version }
        return version
    }

    /// The versionCode the notice offers: GitHub's newest, if it is above this copy's and was not dismissed.
    public var offered: Int64? {
        let newest = store.newestVersion
        return newest > installedVersion && newest != store.dismissedVersion ? newest : nil
    }

    /// The player dismissed the notice: that version is not offered again.
    public func dismiss() {
        if let offered { store.dismissedVersion = offered }
    }

    // The release workflow writes "<!-- versionCode: N -->" on a line of its own in the notes; anchorsMatchLines' $
    // also ends a line at the \r\n that GitHub's editor writes
    private nonisolated static let versionMarker = try! NSRegularExpression(
        pattern: "^<!-- versionCode: ([0-9]{1,10}) -->$", options: [.anchorsMatchLines]
    )

    /// The versionCode in the notes of json, GitHub's answer about the `ptb` pre-release; nil for an answer that is not
    /// that release, or whose notes have no one versionCode marker.
    public nonisolated static func versionCode(_ json: String) -> Int64? {
        guard let release = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
              release["tag_name"] as? String == "ptb", release["draft"] as? Bool != true
        else { return nil }
        let body = release["body"] as? String ?? ""
        let markers = versionMarker.matches(in: body, range: NSRange(location: 0, length: NSString(string: body).length))
        guard markers.count == 1 else { return nil }
        let digits = NSString(string: body).substring(with: markers[0].range(at: 1))
        guard let version = Int64(digits), version > 0 else { return nil }
        return version
    }
}
