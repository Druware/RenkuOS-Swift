// The Swift library's calls into the C++ library (Mixed.h): value types, std::string,
// std::vector, std::optional, std::expected, the SWIFT_SHARED_REFERENCE class and a thread_local.
// Each function returns one line of mixedReport() (Exposed.swift), which also calls call_once.
import CxxStdlib
import MixedCxx

func greetLine() -> String {
	let s = String(greet(std.string("haiku")))
	return "greet: \(s) \(s.utf8.count)"
}

func vectorLine() -> String {
	let v = upTo(5)
	return "vector: \(Array(v)) size \(v.size()) sum \(v.reduce(0, +))"
}

func pointLine() -> String {
	let p = Point(x: -3, y: 4)
	return "point: \(p.x) \(p.y) \(p.manhattan())"
}

func digitLine(_ c: Character) -> String {
	let value = Optional(fromCxx: digitValue(CChar(truncatingIfNeeded: c.asciiValue!)))
	return "digit \(c): \(value.map(String.init) ?? "nil")"
}

/// expected::value() and error() return references, which Swift does not import; pointee and
/// errorOf (Mixed.h) do their jobs.
func halfLine(_ x: Int32) -> String {
	let e = checkedHalf(x)
	return "half \(x): \(e.has_value()) \(e.has_value() ? String(e.pointee) : String(errorOf(e)))"
}

/// Two Swift references to one Tally; both are released on return, which deletes it.
func tallyLine() -> String {
	let t = Tally.create()!
	let u = t
	_ = t.add(1)
	_ = u.add(2)
	return "tally: \(t.add(3)) live \(Tally.live())"
}

func tlsLine() -> String {
	let a = bumpThreadLocal()
	let b = bumpThreadLocal()
	return "thread_local: \(a) \(b) new thread \(bumpOnNewThread()) this thread \(bumpThreadLocal())"
}
