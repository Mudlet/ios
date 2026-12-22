import Foundation
import Testing
@testable import MudletCore

struct ProblemReportTests {
    private let password = #"S3cret "pw"&more"#
    private let login = "Heroine"
    private var redactor: Redactor { Redactor(passwords: [password], logins: [login], names: [], hosts: []) }

    @Test func takesOutPasswordsAndLoginsInEveryFormALogLineCarriesThem() {
        let lines = [
            "sent \(password)",
            #"json {"password":"S3cret \"pw\"&more"}"#,
            "url ?p=S3cret+%22pw%22%26more and ?p=S3cret%20%22pw%22%26more",
            "welcome, heroine! HEROINE logged in",
        ]
        let text = composeReport(header: ["header \(login)"], log: lines, redactor: redactor)
        for secret in ["s3cret", "pw%22", "eroine"] { #expect(!text.lowercased().contains(secret), "\(secret) in:\n\(text)") }
        #expect(text.contains("sent \(Redactor.password)"), "\(text)")
        #expect(text.contains("welcome, \(Redactor.login)! \(Redactor.login) logged in"), "\(text)")
        #expect(text.hasPrefix("header \(Redactor.login)\n"), "\(text)")
    }

    @Test func takesOutAPairingsSecretOnItsOwn() throws {
        let key = String(repeating: "kEy-", count: 10) + "AAA"
        let fingerprint = Array(repeating: "AB", count: 32).joined(separator: ":")
        let json = #"{"s":"wss://intro.example.org/ws","id":"BBBBBBBBBBBBBBBBBBBBBB","fp":"\#(fingerprint)","k":"\#(key)"}"#
        let redactor = Redactor(passwords: [try #require(RemotePairing(json: json)).json], logins: [], names: [], hosts: [])
        #expect(redactor.redact("k=\(key).") == "k=[password].")
    }

    @Test func aSecretThatHoldsAnotherGoesWhole() {
        #expect(Redactor(passwords: ["hero2024"], logins: ["hero"], names: [], hosts: []).redact("x hero2024 y") == "x [password] y")
        #expect(Redactor(passwords: [""], logins: ["hero", ""], names: [], hosts: []).redact("hero ok") == "[login] ok")
    }

    @Test func takesOutTheProfilesNamesAndGameAddressesWhereTheyStandAsWords() {
        let redactor = Redactor(passwords: [], logins: [], names: ["Dark Realm", "a"], hosts: ["realm.example.org"])
        let lines = [
            "MudletEngine: Dark Realm is given its login",
            "loading /data/user/0/org.mudlet.mudlet/files/mudlet/profiles/Dark%20Realm/current/1.xml",
            #"Host::saveForClose() WARNING - "dark realm" is not saved"#,
            "MudletEngine: downloading the map from www.realm.example.org",
            "a map of a realm",
            "Dark Realm_2 and realm.example.org:4000, 2a",
        ]
        #expect(
            lines.map(redactor.redact) == [
                "MudletEngine: \(Redactor.profile) is given its login",
                "loading /data/user/0/org.mudlet.mudlet/files/mudlet/profiles/\(Redactor.profile)/current/1.xml",
                #"Host::saveForClose() WARNING - "\#(Redactor.profile)" is not saved"#,
                "MudletEngine: downloading the map from www.\(Redactor.host)",
                "\(Redactor.profile) map of \(Redactor.profile) realm",
                "\(Redactor.profile)_2 and \(Redactor.host):4000, 2\(Redactor.profile)",
            ]
        )
        #expect(redactor.redact("Darker Realms and data") == "Darker Realms and data")
        #expect(redactor.redact("realmXexample.org") == "realmXexample.org")
    }

    @Test func aLabelPutInIsNotTakenForANameAfterIt() {
        let redactor = Redactor(passwords: [], logins: ["file"], names: ["Game", "Address"], hosts: ["r.example"])
        #expect(
            redactor.redact("Game at r.example as file, address")
                == "\(Redactor.profile) at \(Redactor.host) as \(Redactor.login), \(Redactor.profile)"
        )
    }

    @Test func secretsThatOverlapGoAsOne() {
        #expect(Redactor(passwords: ["bcdef"], logins: ["ab"], names: [], hosts: []).redact("x abcdef y") == "x \(Redactor.password) y")
    }

    @Test func aNameOfDigitsIsNotTakenOutOfALongerNumber() {
        let redactor = Redactor(passwords: [], logins: [], names: ["1"], hosts: ["10.0.2.2"])
        #expect(
            redactor.redact("12-11 10:00:01.123 1 at 10.0.2.2:23, not 110.0.2.25")
                == "12-11 10:00:01.123 \(Redactor.profile) at \(Redactor.host):23, not 110.0.2.25"
        )
    }

    @Test func positionsAreUtf16UnitsAroundTextOutsideTheBasicPlane() {
        let redactor = Redactor(passwords: ["pw"], logins: [], names: ["Ré"], hosts: [])
        #expect(redactor.redact("🐉 pw 🐉 Ré 🐉") == "🐉 \(Redactor.password) 🐉 \(Redactor.profile) 🐉")
    }

    @Test func readsTheProfilesNamesHostsAndLoginsFromTheEnginesFolders() throws {
        let files = FileManager.default
        let profiles = files.temporaryDirectory.appendingPathComponent("profiles-\(UUID().uuidString)")
        try files.createDirectory(at: profiles, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: profiles) }
        #expect(StoredProfiles.read(profiles.appendingPathComponent("none"), engineListsProfiles: false)?.names == [])
        #expect(
            StoredProfiles.read(profiles.appendingPathComponent("none"), engineListsProfiles: true) == nil,
            "the engine's profiles are elsewhere, so what they hold could not be taken out")
        try files.createDirectory(at: profiles.appendingPathComponent("Dark Realm"), withIntermediateDirectories: false)
        try item("realm.example.org").write(to: profiles.appendingPathComponent("Dark Realm/url"))
        try item("Heroine").write(to: profiles.appendingPathComponent("Dark Realm/login"))
        try files.createDirectory(at: profiles.appendingPathComponent("Bare"), withIntermediateDirectories: false)
        try Data("[]".utf8).write(to: profiles.appendingPathComponent("profile-order.json"))
        let read = try #require(StoredProfiles.read(profiles, engineListsProfiles: false))
        #expect(Set(read.names) == ["Dark Realm", "Bare"])
        #expect(Set(read.hosts) == ["realm.example.org", ""])
        #expect(Set(read.logins) == ["Heroine", ""])
        try Data([0, 0]).write(to: profiles.appendingPathComponent("Bare/url"))
        #expect(StoredProfiles.read(profiles, engineListsProfiles: false) == nil, "an unreadable host withholds the log")
    }

    @Test func readsEachProfilesProxyAndTheSecretsAnEarlierMudletLeftInItsFolder() throws {
        let files = FileManager.default
        let profiles = files.temporaryDirectory.appendingPathComponent("profiles-\(UUID().uuidString)")
        let current = profiles.appendingPathComponent("Dark Realm/current")
        try files.createDirectory(at: current, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: profiles) }
        try hostFile(proxyUser: "sock&amp;user", proxyHost: "proxy.example.net").write(to: current.appendingPathComponent("2024-01-01#10-00-00.xml"))
        try hostFile(proxyUser: "older-user", proxyHost: "").write(to: current.appendingPathComponent("2023-01-01#10-00-00.xml"))
        try Data("not xml".utf8).write(to: current.appendingPathComponent("broken.xml"))
        try item("hunter2").write(to: profiles.appendingPathComponent("Dark Realm/password"))
        try item("irc-secret").write(to: profiles.appendingPathComponent("Dark Realm/irc_password"))
        let read = try #require(StoredProfiles.read(profiles, engineListsProfiles: false))
        #expect(Set(read.proxyLogins) == ["sock&user", "older-user"])
        #expect(read.proxyHosts == ["proxy.example.net"])
        #expect(Set(read.passwords) == ["hunter2", "irc-secret"])
        try Data([0, 0]).write(to: profiles.appendingPathComponent("Dark Realm/password"))
        #expect(StoredProfiles.read(profiles, engineListsProfiles: false) == nil, "an unreadable password withholds the log")
    }

    @Test func takesTheProxyPasswordAnOlderMudletSavedInTheFile_andWithholdsTheLogWhereAFileCannotBeRead() throws {
        let files = FileManager.default
        let profiles = files.temporaryDirectory.appendingPathComponent("profiles-\(UUID().uuidString)")
        let current = profiles.appendingPathComponent("Dark Realm/current")
        try files.createDirectory(at: current, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: profiles) }
        try hostFile(proxyUser: "user", proxyHost: "proxy.example.net", proxyPassword: "pr&amp;xy-pw")
            .write(to: current.appendingPathComponent("1.xml"))
        #expect(try #require(StoredProfiles.read(profiles, engineListsProfiles: false)).passwords == ["pr&xy-pw"])
        try Data().write(to: current.appendingPathComponent("empty.xml"))
        #expect(StoredProfiles.read(profiles, engineListsProfiles: false) != nil, "an empty save is a broken one, which holds nothing to take out")
        // A save that cannot be read, which a folder of a save's name stands for wherever a file's permissions do not
        try files.createDirectory(at: current.appendingPathComponent("2.xml"), withIntermediateDirectories: false)
        #expect(StoredProfiles.read(profiles, engineListsProfiles: false) == nil, "its proxy could not be taken out of the log")
    }

    @Test func aSavesHostTagIsReadWholeHoweverTheFileComesInChunks() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("save-\(UUID().uuidString).xml")
        let save = hostFile(proxyUser: "user", proxyHost: "proxy.example.net", proxyPassword: "pw")
        try save.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        for chunk in [1, 7, 64, 1 << 16] where chunk < save.count || chunk == 1 << 16 {
            let head = try #require(StoredProfiles.hostHead(file, chunk: chunk))
            let text = String(decoding: head, as: UTF8.self)
            #expect(text.contains(#"mProxyPassword="pw">"#), "chunk \(chunk)")
            if chunk < 64 { #expect(head.count < save.count, "stops after the Host tag, chunk \(chunk)") }
        }
    }

    @Test func aReportTakesOutEverySecretTheAppAndTheEngineHold() {
        let stored = StoredProfiles(
            names: ["Dark Realm"], hosts: ["realm.example.org"], logins: ["Heroine"],
            proxyHosts: ["proxy.example.net"], proxyLogins: ["sockuser"], passwords: ["hunter2"])
        let known = [Profile(name: "Bright Realm", host: "bright.example.org", login: "Hero")]
        let proxies = [Proxy(use: true, host: "socks.example.com", port: 1080, user: "proxyhero")]
        let (redactor, complete) = reportRedaction(passwords: ["keychain-pw"], stored: stored, known: known, proxies: proxies)
        #expect(complete)
        let line = "Dark Realm Bright Realm realm.example.org bright.example.org Heroine Hero proxy.example.net "
            + "sockuser hunter2 socks.example.com proxyhero keychain-pw"
        #expect(
            redactor.redact(line)
                == [
                    Redactor.profile, Redactor.profile, Redactor.host, Redactor.host, Redactor.login, Redactor.login,
                    Redactor.host, Redactor.login, Redactor.password, Redactor.host, Redactor.login, Redactor.password,
                ].joined(separator: " "))
        #expect(!reportRedaction(passwords: nil, stored: stored, known: [], proxies: []).complete)
        #expect(!reportRedaction(passwords: [], stored: nil, known: known, proxies: []).complete)
        #expect(reportRedaction(passwords: [], stored: nil, known: known, proxies: []).redactor.redact("Hero") == Redactor.login)
        #expect(!reportRedaction(passwords: [], stored: stored, known: [], proxies: nil).complete, "an open game's proxy unread")
        #expect(reportRedaction(passwords: [], stored: stored, known: [], proxies: []).complete)
    }

    // A name the same as a placeholder's word is taken out once, not again inside the placeholder
    @Test func aReportsHeaderIsRedactedOnce() {
        let redactor = reportRedaction(
            passwords: [], stored: StoredProfiles(names: [], hosts: [], logins: []),
            known: [Profile(name: "iOS", host: "x.example"), Profile(name: "profile", host: "y.example")], proxies: []
        ).redactor
        let report = redactedReport(header: ["iOS: 18.0"], log: nil, redactor: redactor)
        #expect(report.header == ["\(Redactor.profile): 18.0"])
        #expect(report.text.hasPrefix("\(Redactor.profile): 18.0\n"))
    }

    @Test func aLogKeepsItsNewestLines() {
        #expect(newestLines((1...10).lazy.map(String.init), keeping: 3) == ["8", "9", "10"])
        #expect(newestLines((1...2).lazy.map(String.init), keeping: 3) == ["1", "2"])
        #expect(newestLines(EmptyCollection<String>(), keeping: 3).isEmpty)
        #expect(newestLines(["a"], keeping: 0).isEmpty)
    }

    @Test func keepsTheNewestLinesThatFitAndSaysHowManyAreLeftOut() {
        let log = (1...100).map { "line \($0) ".padding(toLength: 50, withPad: ".", startingAt: 0) }
        let text = composeReport(header: ["head"], log: log, redactor: redactor, maxChars: 1_000)
        #expect(text.utf16.count <= 1_000)
        #expect(text.contains("line 100 "), "\(text)")
        #expect(!text.contains("line 1 "), "\(text)")
        let kept = text.split(separator: "\n").filter { $0.hasPrefix("line ") }.count
        #expect(text.contains("(\(100 - kept) older lines left out)"), "\(text)")
        #expect(!composeReport(header: ["head"], log: Array(log.prefix(2)), redactor: redactor).contains("left out"))
    }

    @Test func aLongReportStillFitsAGitHubIssueWithRoomForWhatHappened() {
        let log = (1...10_000).map { "line \($0) ".padding(toLength: 120, withPad: ".", startingAt: 0) }
        let text = composeReport(header: ["head"], log: log, redactor: redactor)
        #expect(text.contains("line 10000 "))
        #expect(text.utf16.count + 5_000 <= Self.gitHubIssueBodyMaxChars, "\(text.utf16.count) characters")
    }

    @Test func aLogThatCouldNotBeCleanedIsLeftOutWhole() {
        #expect(composeReport(header: ["head \(login)"], log: nil, redactor: redactor) == "head \(Redactor.login)\n\n\(logWithheld)\n")
    }

    @Test func theIssueAddressCarriesTheSummaryAndStaysShort() throws {
        let summary = ["App: org.mudlet.mudlet 1.0 (5)", "iOS: 18.0"]
        let url = newIssueUrl(summary)
        #expect(url.hasPrefix("\(issuesUrl)?body="), "\(url)")
        #expect(!url.contains("+"), "spaces as %20, which GitHub reads in a query: \(url)")
        let body = try #require(URLComponents(string: url)?.queryItems?.first { $0.name == "body" }?.value)
        for line in summary { #expect(body.contains(line), "\(body)") }
        #expect(url.utf16.count < 2_000)
    }

    @Test func readsAProfileItemAsTheEngineWritesIt() {
        #expect(readQString(item("Héroïne")) == "Héroïne")
        #expect(readQString(item("")) == "")
        #expect(readQString(item(nil)) == "")
        #expect(readQString(Data([0, 0, 0, 9, 0])) == nil)
        #expect(readQString(Data([0, 0])) == nil)
    }

    // The start of a profile's file as Mudlet writes it, its Host element's proxy attributes escaped as XML escapes them
    private func hostFile(proxyUser: String, proxyHost: String, proxyPassword: String = "") -> Data {
        Data(
            """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE MudletPackage>
            <MudletPackage version="1.001">
                <HostPackage>
                    <Host autoClearCommandLineAfterSend="no" mUseProxy="yes" mProxyAddress="\(proxyHost)" mProxyPort="1080" mProxyUsername="\(proxyUser)" mProxyPassword="\(proxyPassword)">
                        <name>Dark Realm</name>
                    </Host>
                </HostPackage>
            </MudletPackage>
            """.utf8)
    }

    // A profile item as the engine's ProfileStore writes it
    private func item(_ text: String?) -> Data {
        guard let text else { return Data([0xFF, 0xFF, 0xFF, 0xFF]) }
        let utf16 = text.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
        let count = UInt32(utf16.count)
        return Data([UInt8(count >> 24), UInt8(count >> 16 & 0xFF), UInt8(count >> 8 & 0xFF), UInt8(count & 0xFF)] + utf16)
    }

    // The most GitHub takes in an issue's body
    private static let gitHubIssueBodyMaxChars = 65_536
}
