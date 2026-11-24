// Checks the Swift Dispatch overlay: DispatchQueue.async and sync, DispatchGroup,
// DispatchSemaphore, a repeating DispatchSource timer cancelled after 5 fires, and
// DispatchQueue.concurrentPerform. No Swift Concurrency here; waits are bounded so a broken
// primitive fails instead of hanging. Prints PASS and exits 0, or FAIL and exits 1.
import Dispatch
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}
func within(_ seconds: Int) -> DispatchTime { .now() + .seconds(seconds) }

// async and sync on a serial queue: sync runs after the asyncs queued before it.
let serial = DispatchQueue(label: "serial")
var order: [Int] = []
for i in 0..<10 { serial.async { order.append(i) } }
let seen = serial.sync { order }
check("serial async then sync", seen == Array(0..<10), "\(seen)")

// DispatchGroup over the global concurrent queue.
let group = DispatchGroup()
let lock = DispatchQueue(label: "lock")
var sum = 0
for i in 1...100 {
	DispatchQueue.global().async(group: group) { lock.sync { sum += i } }
}
check("DispatchGroup wait", group.wait(timeout: within(10)) == .success)
check("DispatchGroup sum", lock.sync { sum } == 5050, "\(lock.sync { sum })")

let notified = DispatchSemaphore(value: 0)
group.notify(queue: .global()) { notified.signal() }
check("DispatchGroup notify", notified.wait(timeout: within(10)) == .success)

// DispatchSemaphore as a counting semaphore: at most 2 holders at once.
let slots = DispatchSemaphore(value: 2)
let done = DispatchGroup()
var holders = 0, maxHolders = 0
for _ in 0..<20 {
	DispatchQueue.global().async(group: done) {
		slots.wait()
		lock.sync { holders += 1; maxHolders = max(maxHolders, holders) }
		usleep(1000)
		lock.sync { holders -= 1 }
		slots.signal()
	}
}
check("DispatchSemaphore holders done", done.wait(timeout: within(10)) == .success)
check("DispatchSemaphore limit", lock.sync { maxHolders } <= 2, "\(lock.sync { maxHolders })")

// A repeating timer cancelled from its own handler after 5 fires.
let timerQueue = DispatchQueue(label: "timer")
let timer = DispatchSource.makeTimerSource(queue: timerQueue)
let cancelled = DispatchSemaphore(value: 0)
var fires = 0
timer.setEventHandler {
	fires += 1
	if fires == 5 { timer.cancel() }
}
timer.setCancelHandler { cancelled.signal() }
timer.schedule(deadline: .now() + .milliseconds(20), repeating: .milliseconds(20))
timer.resume()
check("timer cancelled", cancelled.wait(timeout: within(10)) == .success)
usleep(100_000)
check("timer fired 5 times", timerQueue.sync { fires } == 5, "\(timerQueue.sync { fires })")

// concurrentPerform: every iteration runs exactly once.
let hits = UnsafeMutableBufferPointer<Int>.allocate(capacity: 1000)
hits.initialize(repeating: 0)
DispatchQueue.concurrentPerform(iterations: 1000) { hits[$0] += 1 }
check("concurrentPerform", hits.allSatisfy { $0 == 1 })
hits.deallocate()

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
