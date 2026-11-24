// Smoke test for the aarch64-unknown-haiku stdlib: prints one line per check, then PASS and
// exits 0, or FAIL and exits 1. With --trap it overflows an Int on purpose, which must trap.
#if canImport(Glibc)
import Glibc
#else
import Darwin  // only to sanity-check the test itself on the Mac
#endif

var failures = 0

func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

// Strings and Unicode: the family emoji is one grapheme made of five scalars.
let s = "Ça va? 👨‍👩‍👧 ß"
check("grapheme count", s.count == 10, "\(s.count)")
check("unicode scalars", s.unicodeScalars.count == 14, "\(s.unicodeScalars.count)")
check("uppercased", s.uppercased() == "ÇA VA? 👨‍👩‍👧 SS", s.uppercased())
let digits = try! Regex("[0-9]+")
let match = try? digits.firstMatch(in: "abc 123 def")
check("regex", match.map { String("abc 123 def"[$0.range]) } == "123")

// Collections.
let numbers = [5, 3, 9, 1, 7]
check("array sort/map/reduce", numbers.sorted() == [1, 3, 5, 7, 9] && numbers.map { $0 * 2 }.reduce(0, +) == 50)
var counts: [String: Int] = [:]
for word in "the cat and the hat and the bat".split(separator: " ") { counts[String(word), default: 0] += 1 }
check("dictionary", counts["the"] == 3 && counts["and"] == 2 && counts.count == 5, "\(counts)")
let a: Set = [1, 2, 3, 4], b: Set = [3, 4, 5]
check("set", a.intersection(b) == [3, 4] && a.union(b).count == 5 && a.subtracting(b) == [1, 2])

// A class whose deinit runs when the last reference goes away.
var log: [String] = []
final class Resource {
	let name: String
	init(_ name: String) { self.name = name }
	deinit {
		print("deinit \(name)")
		log.append(name)
	}
}
do { let r = Resource("r1"); _ = r.name }
check("deinit ran", log == ["r1"], "\(log)")

// A protocol with a generic function over it.
protocol Shape { var area: Double { get } }
struct Square: Shape { var side: Double; var area: Double { side * side } }
struct Circle: Shape { var radius: Double; var area: Double { 3.0 * radius * radius } }
func totalArea<S: Sequence>(_ shapes: S) -> Double where S.Element == any Shape {
	shapes.reduce(0) { $0 + $1.area }
}
check("protocol + generic", totalArea([Square(side: 2), Circle(radius: 1)] as [any Shape]) == 7)

// An enum with payloads.
enum Token: Equatable { case number(Int), word(String), pair(Int, String), end }
func describe(_ t: Token) -> String {
	switch t {
	case .number(let n): return "n\(n)"
	case .word(let w): return "w\(w)"
	case let .pair(n, w): return "p\(n)\(w)"
	case .end: return "end"
	}
}
check("enum payloads", [Token.number(4), .word("x"), .pair(1, "y"), .end].map(describe) == ["n4", "wx", "p1y", "end"])

// throws / catch.
enum ParseError: Error, Equatable { case notANumber(String) }
func parse(_ text: String) throws -> Int {
	guard let n = Int(text) else { throw ParseError.notANumber(text) }
	return n
}
do {
	let sum = try parse("40") + parse("2")
	check("throws ok", sum == 42)
	_ = try parse("forty")
	check("throws error", false, "no error thrown")
} catch let error as ParseError {
	check("throws error", error == .notANumber("forty"), "\(error)")
} catch {
	check("throws error", false, "\(error)")
}

// String(describing:) of a struct uses runtime reflection metadata.
struct Point { var x: Int; var y: Int }
check("String(describing:)", String(describing: Point(x: 1, y: -2)) == "Point(x: 1, y: -2)",
	String(describing: Point(x: 1, y: -2)))

// CommandLine.arguments.
let args = CommandLine.arguments
print("arguments: \(args)")
check("arguments", args.count >= 1 && args.dropFirst().allSatisfy { $0 == "--trap" || $0 == "alpha" })

if args.contains("--trap") {
	print("overflowing Int.max on purpose")
	fflush(stdout)
	let big = Int.max - 1 + args.count  // args.count >= 2 here, so this overflows and traps
	print("not reached: \(big)")
	exit(3)
}

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
