// The Swift functions main.cpp calls through the generated header MixedSwift-Swift.h. One is
// internal, so the header needs -emit-clang-header-min-access internal, as WebKit's does.
import MixedCxx

/// Prints what Swift gets from the C++ library, one line per check (Values.swift).
@_expose(Cxx)
public func mixedReport() {
	print(greetLine())
	print(vectorLine())
	print(pointLine())
	print(digitLine("7"))
	print(digitLine("x"))
	print(halfLine(8))
	print(halfLine(3))
	print(tallyLine())
	print("tally live after: \(Tally.live())")
	print(tlsLine())
	print("call_once runs: \(callOnceFromThreads(4)) \(callOnceFromThreads(4))")
}

/// The sum of 0 ..< n, through the C++ library's std::vector.
@_expose(Cxx)
public func mixedVectorSum(_ n: Int32) -> Int {
	upTo(n).reduce(0) { $0 + Int($1) }
}

/// The total of a Tally that is given 1 ... n, released on return.
@_expose(Cxx)
func mixedTallyTotal(_ n: Int32) -> Int32 {
	let t = Tally.create()!
	var total: Int32 = 0
	for i in 1...n {
		total = t.add(i)
	}
	return total
}
