#if DEBUG
    import Foundation
    import QuartzCore
    import UIKit

    /// A probe, never for main: writes to the file `-walkProbe` names, each second, the app's CPU and memory, and with
    /// `-walkFrames YES` the frames it drew and the longest gap between two.
    @MainActor
    final class WalkProbe: NSObject {
        static var shared: WalkProbe?
        nonisolated(unsafe) private let file: FileHandle
        private var link: CADisplayLink?
        private var last: CFTimeInterval = 0
        private var ticks = 0
        private var longest: CFTimeInterval = 0
        private var late = 0
        private var lines = 0
        private var timer: DispatchSourceTimer?

        static func start() {
            guard let path = UserDefaults.standard.string(forKey: "walkProbe") else { return }
            if !FileManager.default.fileExists(atPath: path) {
                FileManager.default.createFile(atPath: path, contents: nil)
            }
            guard let file = FileHandle(forWritingAtPath: path) else { return }
            file.seekToEndOfFile()
            shared = WalkProbe(file)
        }

        private init(_ file: FileHandle) {
            self.file = file
            super.init()
            write("started pid \(getpid())")
            if UserDefaults.standard.bool(forKey: "walkFrames") {
                let link = CADisplayLink(target: self, selector: #selector(tick))
                link.add(to: .main, forMode: .common)
                self.link = link
            }
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + 1, repeating: 1)
            timer.setEventHandler { MainActor.assumeIsolated { WalkProbe.shared?.second() } }
            timer.resume()
            self.timer = timer
        }

        nonisolated func write(_ text: String) {
            file.write(Data((String(format: "%.3f ", Date().timeIntervalSince1970) + text + "\n").utf8))
        }

        @objc private func tick(_ link: CADisplayLink) {
            let now = CACurrentMediaTime()
            if last > 0 {
                let gap = now - last
                longest = max(longest, gap)
                if gap > 0.034 { late += 1 }
                if gap > 0.25 { write(String(format: "gap %.0f ms", gap * 1000)) }
            }
            last = now
            ticks += 1
        }

        private var lastCPU = 0.0
        private func second() {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let cpu =
                Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
                + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(task_self_trap(), task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            let mb = result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
            write(
                String(
                    format: "second cpu %.0f%% mem %.1f MB frames %d late %d longest %.0f ms lines %d state %d",
                    (cpu - lastCPU) * 100, mb, ticks, late, longest * 1000, lines,
                    UIApplication.shared.applicationState.rawValue))
            lastCPU = cpu
            ticks = 0
            late = 0
            longest = 0
            lines = 0
        }

        static func line(_ text: String) {
            guard let shared else { return }
            shared.lines += 1
            guard text.contains("BURST ") || text.contains("FIGHT OVER") else { return }
            shared.write("arrived \(text)")
            DispatchQueue.main.async {
                CATransaction.setCompletionBlock { shared.write("shown \(text)") }
            }
        }
    }
#endif
