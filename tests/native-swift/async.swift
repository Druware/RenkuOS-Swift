// async/await on the dispatch global executor: a TaskGroup of 200 child tasks, each doing a little
// CPU work and recording its pthread, an async function chain, and an actor. More than one distinct
// thread must show up. Prints PASS and exits 0, or FAIL and exits 1.
import Synchronization
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

let threads = Mutex<Set<UInt>>([])

func work(_ seed: Int) -> Int {
	var x = seed
	for _ in 0..<200_000 { x = x &* 6364136223846793005 &+ 1442695040888963407 }
	return x & 1
}

func square(_ n: Int) async -> Int { n * n }
func sumOfSquares(_ n: Int) async -> Int {
	var total = 0
	for i in 1...n { total += await square(i) }
	return total
}

actor Counter {
	var value = 0
	func add(_ n: Int) { value += n }
}

let counter = Counter()
let total = await withTaskGroup(of: Int.self) { group in
	for i in 0..<200 {
		group.addTask {
			threads.withLock { _ = $0.insert(UInt(bitPattern: pthread_self())) }
			await counter.add(1)
			return work(i) >= 0 ? 1 : 0
		}
	}
	return await group.reduce(0, +)
}
check("200 children finished", total == 200, "\(total)")
let counted = await counter.value
check("actor saw every child", counted == 200, "\(counted)")
check("async chain", await sumOfSquares(10) == 385)
let distinct = threads.withLock { $0.count }
print("distinct threads: \(distinct)")
check("ran on more than one thread", distinct > 1, "\(distinct)")

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
