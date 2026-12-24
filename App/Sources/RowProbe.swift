import SwiftUI

@MainActor
enum RowProbe {
    static let fix = UserDefaults.standard.string(forKey: "rowFix") ?? "none"
    static let start = Date()

    static func trace(_ what: String) {
        let line = "\(String(format: "%.3f", Date().timeIntervalSince(start))) \(what)\n"
        let file = URL(fileURLWithPath: "/tmp/row-trace.log")
        if let handle = try? FileHandle(forWritingTo: file) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: file)
        }
    }

    struct Style: ViewModifier {
        func body(content: Content) -> some View {
            if RowProbe.fix == "plain" { content.buttonStyle(.plain) } else { content }
        }
    }
}
