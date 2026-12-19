import MudletCore
import MudletCoreTesting
import Testing

@testable import Mudlet

@MainActor
struct AppEngineTests {
    private func makeEngine() throws -> AppEngine {
        let passwords = PasswordStore(items: MemorySecrets())
        let control = FakeEngineControl(host: nil)
        let engine = AppEngine(passwords: passwords, control: control)
        control.host = engine
        return engine
    }

    @Test func aSavedProfileConnectsAndShowsTheGame() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example", port: 4000), password: "secret")
        #expect(engine.profiles.map(\.name) == ["Fake"])
        #expect(engine.hasPassword("Fake"))

        let game = try #require(try engine.connect("Fake"))
        #expect(game.connection == "connected")
        #expect(game.lines.map(\.text) == ["Welcome to Fake MUD!", "", "What is your name? "])
        #expect(game.lines.last?.isPrompt == true)
        game.engine.send("Ann")
        #expect(game.hidesInput)
    }

    @Test func deletingAProfileForgetsItsPasswords() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        engine.passwords.set("Fake", "proxy secret", .proxy)
        try engine.delete("Fake")
        #expect(engine.profiles.isEmpty)
        #expect(try engine.passwords.password("Fake") == nil)
        #expect(try engine.passwords.password("Fake", .proxy) == nil)
    }

    @Test func forgettingAPasswordOnSaveRemovesIt() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil, forgetPassword: true)
        #expect(!engine.hasPassword("Fake"))
    }

    @Test func theEngineRefusesABadName() throws {
        let engine = try makeEngine()
        #expect(throws: EngineRefusal.self) {
            try engine.save(Profile(name: "a/b", host: "fake.example"), password: nil)
        }
    }

    @Test func aClosedGameIsGone() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.connect("Fake")
        try engine.close("Fake")
        #expect(engine.game("Fake") == nil)
    }
}
