import Foundation

/// A probe, never to merge: what the console is told as a page opens over it and closes
enum HeldProbe {
    nonisolated(unsafe) static var round = ""
    nonisolated(unsafe) static var fixed = true
    static func log(_ text: String) {
        let line = "\(Date().timeIntervalSince1970) \(round) \(text)\n"
        guard let file = FileHandle(forWritingAtPath: "/tmp/fight/app.log") else { return }
        file.seekToEndOfFile()
        file.write(Data(line.utf8))
        try? file.close()
    }
}
