/// @file bench_swift.swift
/// @brief Swift runtime paths that read thread-local state, timed best of 5 like bench_common.h,
///        to compare the emulated-TLS and native-TLS SDKs (build-swift.sh). current_task is
///        swift_task_getCurrent (one runtime TLS read); tasklocal_get reads a bound @TaskLocal
///        (the current task's TLS read plus the task-local lookup); task_hop awaits a detached
///        task, a round trip through libdispatch's global queues.
///        Usage: bench_swift [name...] (default: all).

enum Local {
	@TaskLocal static var value = 0
}

/// @brief Runs @p body(n) 5 times and prints the best and worst time per operation.
func bench(_ name: String, _ n: Int, _ body: (Int) async -> Int) async {
	let args = CommandLine.arguments.dropFirst()
	guard args.isEmpty || args.contains(name) else { return }
	var best = Double.infinity, worst = 0.0, sink = 0
	for _ in 0..<5 {
		let t0 = ContinuousClock.now
		sink &+= await body(n)
		let (s, atto) = (ContinuousClock.now - t0).components
		let per = (Double(s) * 1e9 + Double(atto) / 1e9) / Double(n)
		best = min(best, per)
		worst = max(worst, per)
	}
	print("\(name) \((best * 10).rounded() / 10) ns/op  (worst \((worst * 10).rounded() / 10), n=\(n), sink \(sink))")
}

@main struct BenchSwift {
	static func main() async {
		await bench("current_task", 10_000_000) { n in
			var s = 0
			for _ in 0..<n { s &+= withUnsafeCurrentTask { $0 == nil ? 0 : 1 } }
			return s
		}
		await bench("tasklocal_get", 10_000_000) { n in
			Local.$value.withValue(1) {
				var s = 0
				for _ in 0..<n { s &+= Local.value }
				return s
			}
		}
		await bench("task_hop", 20_000) { n in
			var s = 0
			for i in 0..<n { s &+= await Task.detached { i }.value }
			return s
		}
	}
}
