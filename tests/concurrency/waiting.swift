// Checks waiting and cancellation on the dispatch executor: Task.sleep wakes tasks in deadline
// order, withCheckedContinuation is resumed from DispatchQueue.global().async, cancelling a task
// cancels its TaskGroup children, and an AsyncStream delivers in order from a producer task.
// Prints PASS and exits 0, or FAIL and exits 1.
import Dispatch
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

actor Log {
	private(set) var entries: [Int] = []
	func append(_ n: Int) { entries.append(n) }
}

// Task.sleep ordering: started longest first, must wake shortest first.
let log = Log()
await withTaskGroup(of: Void.self) { group in
	for ms in [300, 100, 200] {
		group.addTask {
			try? await Task.sleep(for: .milliseconds(ms))
			await log.append(ms)
		}
	}
}
let order = await log.entries
check("Task.sleep order", order == [100, 200, 300], "\(order)")

// A continuation resumed from a dispatch worker thread.
let answer = await withCheckedContinuation { (k: CheckedContinuation<Int, Never>) in
	DispatchQueue.global().async { k.resume(returning: 42) }
}
check("continuation from DispatchQueue.global()", answer == 42, "\(answer)")

// Cancelling the parent task cancels its group's children, which are sleeping for 60 s.
let parent = Task {
	await withTaskGroup(of: Bool.self) { group in
		for _ in 0..<4 {
			group.addTask {
				do {
					try await Task.sleep(for: .seconds(60))
					return false
				} catch {
					return error is CancellationError && Task.isCancelled
				}
			}
		}
		return await group.reduce(true) { $0 && $1 }
	}
}
try? await Task.sleep(for: .milliseconds(100))
let clock = ContinuousClock()
let start = clock.now
parent.cancel()
let childrenCancelled = await parent.value
let elapsed = clock.now - start
check("cancellation reaches children", childrenCancelled)
check("cancelled children stop promptly", elapsed < .seconds(10), "\(elapsed)")

// AsyncStream with the producer on another task.
let (stream, continuation) = AsyncStream.makeStream(of: Int.self)
let producer = Task.detached {
	for i in 1...100 {
		continuation.yield(i)
		if i % 10 == 0 { try? await Task.sleep(for: .milliseconds(1)) }
	}
	continuation.finish()
}
var received: [Int] = []
for await i in stream { received.append(i) }
await producer.value
check("AsyncStream from a producer task", received == Array(1...100), "\(received.count) values")

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
