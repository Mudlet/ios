import Foundation

/// Probe, never to merge: what the console's scrolling does, to a file of the Mac's
@MainActor var probeTraces = UserDefaults.standard.bool(forKey: "probeTrace")
@MainActor private let probeFile: FileHandle? = {
    try? FileManager.default.createDirectory(atPath: "/tmp/fight", withIntermediateDirectories: true)
    let path = "/tmp/fight/trace.log"
    if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
    return FileHandle(forWritingAtPath: path)
}()

@MainActor func probeTrace(_ text: @autoclosure () -> String) {
    guard probeTraces, let probeFile else { return }
    _ = try? probeFile.seekToEnd()
    let now = Date.now.timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)
    probeFile.write(Data((String(format: "%.3f ", now) + text() + "\n").utf8))
}
