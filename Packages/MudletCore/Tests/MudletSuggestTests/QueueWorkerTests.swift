import Dispatch
import Testing
@testable import MudletSuggest

struct QueueWorkerTests {
    @Test func tasksRunInOrderAndACancelledOneNever() {
        let worker = QueueWorker(label: "test")
        let ran = Locked<[Int]>([])
        let done = DispatchSemaphore(value: 0)
        worker.schedule(20) {
            ran.set(ran.get() + [3])
            done.signal()
        }
        let cancelled = worker.schedule(5) { ran.set(ran.get() + [99]) }
        cancelled.cancel()
        worker.schedule(0) { ran.set(ran.get() + [1]) }
        worker.schedule(0) { ran.set(ran.get() + [2]) }
        // Order is what is tested, not speed: a simulator busy with every other test can leave the queue waiting
        #expect(done.wait(timeout: .now() + 120) == .success)
        #expect(ran.get() == [1, 2, 3])
    }
}
