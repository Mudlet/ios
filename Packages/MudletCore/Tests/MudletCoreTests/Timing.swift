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

/// How many times the thread's own time long takes is short's: the fastest of five runs of each, taken in turns, so
/// that a busy runner slows neither more than the other
func growth(_ short: () -> Void, _ long: () -> Void) -> Double {
    func seconds(_ run: () -> Void) -> Double {
        let start = threadSeconds()
        run()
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

/// How many times as long run takes over long as over short, as growth measures it
func timesAsLong<Input>(_ short: Input, _ long: Input, _ run: (Input) -> Void) -> Double {
    growth({ run(short) }, { run(long) })
}
