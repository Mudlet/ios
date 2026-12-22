import Observation

/// Playing through Mudlet on the one PC this device is paired with, as Android's RemotePlay: the pairing, kept in the
/// Keychain with the passwords, and the game there, connected while a screen shows it. The PC keeps the game going while
/// none does, and the next one picks up after the last line had.
@MainActor @Observable
public final class RemotePlay {
    /// The name the pairing is kept under, with `PasswordStore.Kind.remote`: a stored name, Android's
    public nonisolated static let storedAs = "pc"

    /// Why the kept pairing is not to be had, which is not that there is none
    public enum Unread: Sendable, Hashable {
        /// The Keychain did not give it, and may later (`read()`)
        case keychain(SecretItemsError)
        /// What is kept is no pairing this version can use: `forget()` takes it away
        case unusable
    }

    /// The PC this device is paired with; nil for none, or for one not read (`unread`)
    public private(set) var pairing: RemotePairing?
    public private(set) var unread: Unread?
    /// The game on the PC, from when a screen first shows it: another pairing has another, and `forget` leaves none.
    /// Whatever draws it keeps its lines for as long as it is the same one, as the PC sends only those after the last
    public private(set) var engine: RemoteEngine?
    /// How the channel to the PC stands
    public var state: RemoteLink.State { engine?.link.state ?? .stopped }
    /// `RemoteEngine.isCaughtUp`
    public var isCaughtUp: Bool { engine?.isCaughtUp ?? false }
    /// Whether an attempt has failed since the PC last said hello, or since a screen showed the game when none did.
    /// Through the attempts after it too, so that a button to try again stays while VoiceOver is on it
    public private(set) var hasFailed = false

    /// Given why each attempt failed, for the app's log
    @ObservationIgnored public var onFailure: (RemoteFailure) -> Void = { _ in }

    @ObservationIgnored private let passwords: PasswordStore
    @ObservationIgnored private let timing: RemoteLink.Timing
    @ObservationIgnored private let wayIn: (RemotePairing) -> any RemoteWayIn
    /// The screens showing the game: an iPad's windows can each have one
    @ObservationIgnored private var screens: Set<AnyHashable> = []

    /// Reads nothing yet. An install's first run forgets the pairing an earlier install left in the Keychain with its
    /// passwords, and tries again at the next launch when it cannot: until it has (`AppEngine.installRunKey`), the app
    /// is not to `read()`, or it would play through the old PC, nor to `pair`, or the new pairing would be forgotten.
    public init(passwords: PasswordStore, timing: RemoteLink.Timing = .init(), wayIn: @escaping (RemotePairing) -> any RemoteWayIn) {
        self.passwords = passwords
        self.timing = timing
        self.wayIn = wayIn
    }

    /// Looks for the kept pairing while there is none here, and plays there if a screen is showing. Again as a screen
    /// shows, as the Keychain can fail to give one that is there.
    public func read() {
        guard pairing == nil else { return }
        do throws(SecretItemsError) {
            guard let kept = try passwords.password(Self.storedAs, .remote) else { return unread = nil }
            pairing = RemotePairing(json: kept)
            unread = pairing == nil ? .unusable : nil
        } catch {
            unread = .keychain(error)
        }
        connect()
    }

    /// Pairs with the PC in place of any before, and plays there if a screen is showing. False if the pairing could not
    /// be kept: then nothing has changed.
    public func pair(with new: RemotePairing) -> Bool {
        guard passwords.set(Self.storedAs, new.json, .remote) else { return false }
        end()
        pairing = new
        connect()
        return true
    }

    /// Forgets the PC on this device alone: to play through it again takes a pairing link, which may be the same. False if it
    /// could not be forgotten: then nothing has changed.
    public func forget() -> Bool {
        guard passwords.forget(Self.storedAs, .remote) else { return false }
        end()
        pairing = nil
        return true
    }

    /// Connects while the screen shows the game; one that shows it already changes nothing.
    public func start(for screen: some Hashable & Sendable) {
        guard screens.insert(screen).inserted, screens.count == 1 else { return }
        connect()
    }

    /// Closes the channel as the last screen goes.
    public func stop(for screen: some Hashable & Sendable) {
        guard screens.remove(screen) != nil, screens.isEmpty else { return }
        engine?.link.stop()
    }

    /// Tries again now rather than when the wait after the last failure is over.
    public func retry() { engine?.link.retry() }

    private func connect() {
        guard !screens.isEmpty, let pairing else { return }
        hasFailed = false
        let engine = engine ?? make(pairing)
        self.engine = engine
        engine.link.start()
    }

    private func make(_ pairing: RemotePairing) -> RemoteEngine {
        let engine = RemoteEngine(link: RemoteLink(wayIn: wayIn(pairing), timing: timing))
        engine.onState = { [weak self] state in
            switch state {
            case .connecting(after: let failure?):
                self?.hasFailed = true
                self?.onFailure(failure)
            case .attached: self?.hasFailed = false
            case .connecting(after: nil), .stopped: break
            }
        }
        return engine
    }

    private func end() {
        engine?.link.stop()
        engine = nil
        unread = nil
        hasFailed = false
    }
}
