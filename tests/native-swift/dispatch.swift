// A DispatchGroup over a concurrent queue: 64 work items on DispatchQueue(attributes: .concurrent),
// a barrier, then the sum and the number of distinct pthreads they ran on. Waits are bounded so a
// broken primitive fails instead of hanging. Prints PASS and exits 0, or FAIL and exits 1.
import Dispatch
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

let queue = DispatchQueue(label: "work", attributes: .concurrent)
let lock = DispatchQueue(label: "lock")
let group = DispatchGroup()
var sum = 0
var threads = Set<UInt>()
for i in 1...64 {
	queue.async(group: group) {
		usleep(2000) // so items overlap and need more than one worker thread
		lock.sync {
			sum += i
			threads.insert(UInt(bitPattern: pthread_self()))
		}
	}
}
check("group wait", group.wait(timeout: .now() + .seconds(20)) == .success)
check("sum", lock.sync { sum } == 2080, "\(lock.sync { sum })")
var afterBarrier = false
queue.sync(flags: .barrier) { afterBarrier = lock.sync { sum } == 2080 }
check("barrier ran after the work items", afterBarrier)
let distinct = lock.sync { threads.count }
print("distinct threads: \(distinct)")
check("ran on more than one thread", distinct > 1, "\(distinct)")

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
