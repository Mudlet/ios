import MudletCore
import SwiftUI
import UniformTypeIdentifiers
import os

/// Files, links and text dragged from another app onto the main console, taken as desktop Mudlet's console takes them
/// (`TConsole::dropEvent()`, `ConsoleDrop`): each file copied where the engine reads it, named as `GameFiles` names it
/// so a package's drop handler knows it by its suffix, then `dropOnMainConsole` with the copies' paths, the first
/// link's or text's text, and the point where it fell in the screen's pixels from the console's top left, as the
/// engine's main window is the console's area, for `sysDropEvent` and `sysDropUrlEvent`. The console is outlined while
/// a drag is over it. A drop that cannot be read, or that the engine refuses, is told in an alert. While `picking`
/// holds, the files picker shows, for a player who cannot drag, and the files picked are dropped as these are, at the
/// console's middle.
struct ConsoleFileDrop: ViewModifier {
    let game: GameSession
    @Binding var picking: Bool

    @State private var targeted = false
    @State private var size = CGSize.zero
    @State private var problem: LocalizedStringResource?
    @Environment(\.displayScale) private var displayScale

    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "ConsoleFileDrop")

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 8).stroke(.tint, lineWidth: 3).allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL, .url, .item], isTargeted: $targeted) { providers, location in
                let items = providers.map { ($0, Self.item($0)) }.filter { $0.1 != .ignored }
                if items.isEmpty { return false }
                take(items, at: location)
                return true
            }
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: {
                size = $0
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true) {
                result in
                switch result {
                case .success(let picked):
                    take(picked)
                case .failure(let error):
                    Self.log.warning("the picked files were not given: \(String(describing: error), privacy: .private)")
                    problem = .gameDropFailed
                }
            }
            .alert(
                Text(problem ?? .gameDropFailed),
                isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
            ) {
                Button(role: .cancel) {
                    problem = nil
                } label: {
                    Text(.gameOk)
                }
            }
    }

    // A picked file can be read only while its access is held, so it is copied then
    private func take(_ picked: [URL]) {
        let granted = picked.map { $0.startAccessingSecurityScopedResource() }
        defer {
            for (url, held) in zip(picked, granted) where held { url.stopAccessingSecurityScopedResource() }
        }
        drop(
            picked.map { (url: $0, name: $0.lastPathComponent, suffix: nil) }, text: "",
            at: CGPoint(x: size.width / 2, y: size.height / 2))
    }

    private static func item(_ provider: NSItemProvider) -> ConsoleDrop.Item {
        let types = provider.registeredContentTypes
        return ConsoleDrop.item(
            fileURL: types.contains { $0.conforms(to: .fileURL) },
            url: types.contains { $0.conforms(to: .url) },
            text: types.contains { $0.conforms(to: .plainText) },
            data: fileType(provider) != nil,
            named: provider.suggestedName != nil)
    }

    // The type whose data is the file: not a URL's, which only says where a file is
    private static func fileType(_ provider: NSItemProvider) -> UTType? {
        provider.registeredContentTypes.first { $0.conforms(to: .data) && !$0.conforms(to: .url) }
    }

    private func take(_ items: [(NSItemProvider, ConsoleDrop.Item)], at location: CGPoint) {
        Task { @MainActor in
            var files: [(url: URL, name: String, suffix: String?)] = []
            var texts: [String] = []
            let staging = URL.temporaryDirectory.appending(
                path: "drop-\(UUID().uuidString)", directoryHint: .isDirectory)
            defer { try? FileManager.default.removeItem(at: staging) }
            for (n, (provider, item)) in items.enumerated() {
                do {
                    switch item {
                    case .link:
                        texts.append(try await loadLink(provider))
                    case .text:
                        texts.append(try await loadText(provider))
                    case .file:
                        let folder = staging.appending(path: String(n))
                        if let type = Self.fileType(provider) {
                            let staged = try await stage(provider, type: type, into: folder)
                            files.append((staged, provider.suggestedName ?? "", type.preferredFilenameExtension))
                        } else {
                            let staged = try await stageFileURL(provider, into: folder)
                            files.append((staged, staged.lastPathComponent, nil))
                        }
                    case .ignored:
                        break
                    }
                } catch {
                    // The items read are still dropped, as desktop takes those of a drop it can
                    let types = provider.registeredContentTypes.map(\.identifier).joined(separator: " ")
                    let why = String(describing: error)
                    Self.log.warning(
                        "a dropped item (\(types, privacy: .public)) was not read: \(why, privacy: .private)")
                    problem = .gameDropFailed
                }
            }
            // It may have taken until after the engine took a map file to read them. The copies come then too, as each
            // drop's take the place of the last one's
            await game.engine.untilFree()
            drop(files, text: ConsoleDrop.text(texts), at: location)
        }
    }

    private func drop(_ files: [(url: URL, name: String, suffix: String?)], text: String, at location: CGPoint) {
        if files.isEmpty && text.isEmpty { return }
        let folder = URL.cachesDirectory.appending(path: "dropped-files", directoryHint: .isDirectory)
        let copies: [URL]
        do {
            copies = try GameFiles.copyDropped(files, into: folder)
        } catch {
            Self.log.warning("a dropped file was not copied: \(String(describing: error), privacy: .private)")
            problem = .gameDropFailed
            return
        }
        let at = ConsoleDrop.pixels(location.x, location.y, perPoint: displayScale)
        do {
            try game.engine.dropOnMainConsole(paths: copies.map(\.path), text: text, x: at.x, y: at.y)
        } catch {
            Self.log.notice("the engine refused a drop: \(error.reason, privacy: .private)")
            problem = .gameDropRefused(error.reason)
        }
    }

    private func loadLink(_ provider: NSItemProvider) async throws -> String {
        try await loadURL(provider).absoluteString
    }

    private func loadURL(_ provider: NSItemProvider) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, error in
                guard let url else { return continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown)) }
                continuation.resume(returning: url)
            }
        }
    }

    private func loadText(_ provider: NSItemProvider) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: String.self) { text, error in
                guard let text else { return continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown)) }
                continuation.resume(returning: text)
            }
        }
    }

    // A file offered only by where it is, as the Files app can, copied while its access is held
    private func stageFileURL(_ provider: NSItemProvider, into folder: URL) async throws -> URL {
        let url = try await loadURL(provider)
        guard url.isFileURL else { throw CocoaError(.fileReadUnknown) }
        let held = url.startAccessingSecurityScopedResource()
        defer { if held { url.stopAccessingSecurityScopedResource() } }
        return try Self.copy(url, into: folder)
    }

    // The provider's file lasts only while its handler runs, so it is copied in there
    private func stage(_ provider: NSItemProvider, type: UTType, into folder: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                guard let url else { return continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown)) }
                continuation.resume(with: Result { try Self.copy(url, into: folder) })
            }
        }
    }

    private static func copy(_ url: URL, into folder: URL) throws -> URL {
        let copy = folder.appending(path: url.lastPathComponent)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }
}
