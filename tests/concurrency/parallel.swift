// Checks that the dispatch global executor runs tasks in parallel: a TaskGroup of 1000 child
// tasks, each doing a little CPU work, records the pthread it ran on, and more than one distinct
// thread must show up. Prints the distinct thread count, then PASS and exits 0, or FAIL and 1.
import Synchronization
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

let threads = Mutex<Set<UInt>>([])

/// A few hundred microseconds of integer work, so children overlap instead of finishing at once.
func work(_ seed: Int) -> Int {
	var x = seed
	for _ in 0..<200_000 { x = x &* 6364136223846793005 &+ 1442695040888963407 }
	return x & 1
}

let total = await withTaskGroup(of: Int.self) { group in
	for i in 0..<1000 {
		group.addTask {
			threads.withLock { _ = $0.insert(UInt(bitPattern: pthread_self())) }
			return work(i) >= 0 ? 1 : 0
		}
	}
	return await group.reduce(0, +)
}
check("1000 children finished", total == 1000, "\(total)")
let distinct = threads.withLock { $0.count }
print("distinct threads: \(distinct)")
check("ran on more than one thread", distinct > 1, "\(distinct)")

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
