// Checks the main actor under the dispatch executor, from an async main: @MainActor functions
// called from detached tasks run isolated to the main actor, on the dispatch main queue, and
// 100 detached tasks updating @MainActor state 100 times each leave exactly 10,000.
// Prints PASS and exits 0, or FAIL and exits 1.
import Dispatch
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

@MainActor enum Shared { static var total = 0 }

/// Traps unless running on the main actor and on the main queue, which backs it here.
@MainActor func onMain() -> Bool {
	MainActor.preconditionIsolated()
	dispatchPrecondition(condition: .onQueue(.main))
	return true
}

@MainActor func add(_ n: Int) { Shared.total += n }

MainActor.preconditionIsolated("async main runs on the main actor")
check("@MainActor call from a detached task", await Task.detached { await onMain() }.value)
check("MainActor.run from a detached task", await Task.detached {
	await MainActor.run { onMain() }
}.value)

await withTaskGroup(of: Void.self) { group in
	for _ in 0..<100 {
		group.addTask {
			for _ in 0..<100 { await add(1) }
		}
	}
}
check("@MainActor counter", Shared.total == 10_000, "\(Shared.total)")

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
