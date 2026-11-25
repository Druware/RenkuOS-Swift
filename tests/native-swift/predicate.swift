// Foundation's macros: #Predicate filters an array of structs, #Expression computes a value from
// one. Both are expanded by the FoundationMacros library plugin (lib/swift/host/plugins), which
// the compiler loads on RenkuOS; cases.sh checks the compiler's remark and the dumped expansions.
// Prints one line per check, then PASS and exits 0, or FAIL and exits 1.
import Foundation

struct Package {
	var name: String
	var size: Int
	var native: Bool
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

let packages = [
	Package(name: "swift", size: 900, native: true),
	Package(name: "clang", size: 700, native: true),
	Package(name: "icu", size: 40, native: false),
	Package(name: "lld", size: 60, native: true),
]

do {
	let bigNative = #Predicate<Package> { $0.native && $0.size > 100 }
	let names = try packages.filter(bigNative).map(\.name)
	check("#Predicate filter", names == ["swift", "clang"], "\(names)")

	let named = #Predicate<Package> { $0.name.starts(with: "l") || $0.name == "icu" }
	let count = try packages.filter { try named.evaluate($0) }.count
	check("#Predicate evaluate", count == 2, "\(count)")

	let total = #Expression<Package, Int> { $0.size * 2 + 1 }
	let value = try total.evaluate(packages[3])
	check("#Expression evaluate", value == 121, "\(value)")
} catch {
	check("no error", false, "\(error)")
}

print(failures == 0 ? "PASS" : "FAIL")
exit(failures == 0 ? 0 : 1)
