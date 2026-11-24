// Checks the optional modules: Synchronization (Mutex, Atomic) and _Concurrency (async main,
// TaskGroup, Task.sleep, ContinuousClock). tests/concurrency covers the multi-threaded executor.
// Prints PASS and exits 0, or FAIL and exits 1.
// The compiler imports _Concurrency implicitly only for some OSes (Haiku is not one of them,
// lib/Frontend/Frontend.cpp shouldImportConcurrencyByDefault), hence the explicit import.
import _Concurrency
import Synchronization
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

let counter = Atomic<Int>(0)
for _ in 0..<1000 { counter.wrappingAdd(1, ordering: .relaxed) }
check("Atomic", counter.load(ordering: .relaxed) == 1000)

let names = Mutex<[String]>([])
names.withLock { $0.append("a") }
check("Mutex", names.withLock { $0 } == ["a"])

func square(_ n: Int) async -> Int { n * n }
let sum = await withTaskGroup(of: Int.self) { group in
	for i in 1...10 { group.addTask { await square(i) } }
	return await group.reduce(0, +)
}
check("TaskGroup", sum == 385, "\(sum)")

let clock = ContinuousClock()
let start = clock.now
try? await Task.sleep(for: .milliseconds(50))
let elapsed = clock.now - start
check("Task.sleep 50 ms", elapsed >= .milliseconds(50) && elapsed < .seconds(5), "\(elapsed)")

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
