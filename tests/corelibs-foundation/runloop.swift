// CFRunLoop on RenkuOS (pipes and ppoll() in place of Linux's eventfd, timerfd and epoll):
// OperationQueue with dependencies; a Thread running its own RunLoop with a repeating Timer, and
// Thread's default stack size; RunLoop.main with Timer.scheduledTimer and RunLoop.run(until:)
// (timing checked); a Timer added from another thread while the main run loop sleeps;
// DispatchQueue.main.async blocks serviced by RunLoop.main (the CF and libdispatch main-queue
// integration), also posted from other threads; NSCondition; RunLoop.perform. Prints one line per
// check, then PASS and exits 0, or FAIL and 1.
import Foundation
import Dispatch

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

// OperationQueue with dependencies: c runs after a and b, d after c.
let lock = NSLock()
var order: [String] = []
func record(_ s: String) { lock.lock(); order.append(s); lock.unlock() }
let queue = OperationQueue()
queue.maxConcurrentOperationCount = 4
let a = BlockOperation { usleep(20_000); record("a") }
let b = BlockOperation { record("b") }
let c = BlockOperation { record("c") }
let d = BlockOperation { record("d") }
c.addDependency(a)
c.addDependency(b)
d.addDependency(c)
queue.addOperations([d, c, b, a], waitUntilFinished: true)
check("OperationQueue dependencies", order.count == 4 && Array(order.suffix(2)) == ["c", "d"] && Set(order.prefix(2)) == ["a", "b"], "\(order)")

// A Thread with its own RunLoop and a repeating timer that stops the loop after 3 fires.
let threadDone = DispatchSemaphore(value: 0)
var threadFires = 0
var threadWasMain = true
let thread = Thread {
	threadWasMain = Thread.isMainThread
	let timer = Timer(timeInterval: 0.05, repeats: true) { t in
		threadFires += 1
		if threadFires == 3 { t.invalidate() }
	}
	RunLoop.current.add(timer, forMode: .default)
	// Returns once the invalidated timer leaves the mode empty.
	let limit = Date(timeIntervalSinceNow: 5)
	while threadFires < 3 && Date() < limit {
		_ = RunLoop.current.run(mode: .default, before: limit)
	}
	threadDone.signal()
}
thread.name = "runloop-test"
thread.start()
check("Thread RunLoop finished", threadDone.wait(timeout: .now() + 10) == .success)
check("Thread timer fired 3 times", threadFires == 3, "\(threadFires)")
check("Thread is not main", !threadWasMain)
let stackSize = Thread().stackSize
check("Thread default stackSize is 512 KiB", stackSize == 512 * 1024, "\(stackSize)")

// RunLoop.main: a scheduled timer, and run(until:) returning on time.
check("main thread", Thread.isMainThread)
var mainFired = 0
let start = Date()
_ = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in mainFired += 1 }
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
let elapsed = Date().timeIntervalSince(start)
check("Timer.scheduledTimer fired", mainFired == 1, "\(mainFired)")
check("run(until:) took ~0.3 s", elapsed >= 0.29 && elapsed < 1.5, "\(elapsed)")

// A timer added from another thread while the main loop waits must wake it.
var lateFired = false
DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) {
	let t = Timer(timeInterval: 0.05, repeats: false) { _ in lateFired = true }
	RunLoop.main.add(t, forMode: .default)
}
let lateStart = Date()
while !lateFired && Date().timeIntervalSince(lateStart) < 3 {
	_ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 3))
}
check("timer added from another thread", lateFired, "\(Date().timeIntervalSince(lateStart)) s")

// DispatchQueue.main serviced by RunLoop.main.
var mainBlocks: [Int] = []
DispatchQueue.main.async { mainBlocks.append(1) }
DispatchQueue.main.async { mainBlocks.append(2) }
for i in 3...5 {
	DispatchQueue.global().async { DispatchQueue.main.async { mainBlocks.append(i); check("main block on main thread", Thread.isMainThread) } }
}
let dispatchStart = Date()
while mainBlocks.count < 5 && Date().timeIntervalSince(dispatchStart) < 5 {
	_ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.5))
}
check("DispatchQueue.main via RunLoop.main", mainBlocks.count == 5 && Array(mainBlocks.prefix(2)) == [1, 2], "\(mainBlocks)")

// NSCondition: a timed wait that times out, and one that another thread signals.
let cond = NSCondition()
var ready = false
cond.lock()
let timedOut = !cond.wait(until: Date(timeIntervalSinceNow: 0.05))
DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { cond.lock(); ready = true; cond.signal(); cond.unlock() }
while !ready && cond.wait(until: Date(timeIntervalSinceNow: 5)) {}
cond.unlock()
check("NSCondition wait(until:) times out", timedOut)
check("NSCondition signal", ready)

var performed = false
RunLoop.main.perform { performed = true }
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
check("RunLoop.perform", performed)

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
