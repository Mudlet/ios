#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// The CPU time the calling thread has run, in seconds
func threadSeconds() -> Double {
    var now = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &now)
    return Double(now.tv_sec) + Double(now.tv_nsec) / 1e9
}

/// How many times as long run takes over long as over short: the least of five runs of each, taken in turns, of the
/// time the thread itself ran, as LabelStyleTests' growth gives it
func timesAsLong<Input>(_ short: Input, _ long: Input, _ run: (Input) -> Void) -> Double {
    func seconds(_ input: Input) -> Double {
        let start = threadSeconds()
        run(input)
        return threadSeconds() - start
    }
    var fastestShort = Double.infinity
    var fastestLong = Double.infinity
    for _ in 0..<5 {
        fastestShort = min(fastestShort, seconds(short))
        fastestLong = min(fastestLong, seconds(long))
    }
    return fastestLong / fastestShort
}
