// Checks actor isolation under the multi-threaded dispatch executor: 100 tasks each increment an
// actor's counter 1000 times, and the total must be exactly 100,000.
// Prints PASS and exits 0, or FAIL and exits 1.
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

actor Counter {
	private(set) var value = 0
	func increment() { value += 1 }
}

let counter = Counter()
await withTaskGroup(of: Void.self) { group in
	for _ in 0..<100 {
		group.addTask {
			for _ in 0..<1000 { await counter.increment() }
		}
	}
}
let value = await counter.value
check("actor counter", value == 100_000, "\(value)")

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
