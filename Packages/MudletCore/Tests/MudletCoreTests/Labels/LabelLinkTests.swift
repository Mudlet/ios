import Testing
@testable import MudletCore

/// Who follows a tapped label link
struct LabelLinkTests {
    @Test func theEngineFollowsEachLinkButAWebOne() {
        // As the label's text gives it, its whitespace kept: the engine follows only that exact href
        for href in ["send:north ", "prompt:say ", "echo('hi')", "mailto:a@b.c", " SEND:x", "tel:go()", "http", "HTTPS", ":http:x"] {
            #expect(LabelLink.of(href) == .engine(href: href), "\(href)")
        }
        #expect(LabelLink.of(" https://mudlet.org ") == .web(url: "https://mudlet.org"))
        #expect(LabelLink.of("HTTP://mudlet.org") == .web(url: "HTTP://mudlet.org"))
        #expect(LabelLink.of("http:x") == .web(url: "http:x"))
        // Trimmed as Qt trims, as the engine reads the scheme: U+0085 is whitespace to Qt, U+001C is not
        #expect(LabelLink.of("\u{85}https://x") == .web(url: "https://x"))
        #expect(LabelLink.of("\u{1C}https://x") == .engine(href: "\u{1C}https://x"))
    }

    @Test func aPromptLinkIsReadAsTheEngineReadsIt() {
        // The scheme as TLabelModel::followLink() reads it: any case, after Qt's whitespace, with something before the colon
        for href in ["prompt:say ", " PROMPT:say", "\u{85}Prompt:", "prompt:send:x"] {
            #expect(LabelLink.of(href).prompts, "\(href)")
        }
        for href in ["send:prompt:x", "prompt", ":prompt:x", "\u{1C}prompt:x", "prompts:x", "echo('prompt:')"] {
            #expect(!LabelLink.of(href).prompts, "\(href)")
        }
        // A web link is the browser's, never the input line's
        #expect(!LabelLink.of("https://x").prompts)
    }
}
