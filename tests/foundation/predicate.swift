// Foundation macros: #Predicate (expanded at compile time by libFoundationMacros.dylib on the
// macOS host, through swiftc-haiku.sh's -plugin-path) filtering an array, evaluate(), a captured
// value, optional chaining and a string method; #Expression evaluated directly.
// Prints one line per check, then PASS and exits 0, or FAIL and 1.
import FoundationEssentials
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

struct Person {
	var name: String
	var age: Int
	var city: String?
}

let people = [
	Person(name: "Ada", age: 36, city: "London"),
	Person(name: "Alan", age: 41, city: nil),
	Person(name: "Grace", age: 85, city: "New York"),
	Person(name: "Linus", age: 12, city: "Helsinki"),
]
let minimumAge = 18
let adults = #Predicate<Person> { $0.age >= minimumAge }
let aNames = #Predicate<Person> { $0.name.starts(with: "A") && $0.age < 40 }
let withCity = #Predicate<Person> { $0.city?.count ?? 0 > 6 }
do {
	check("filter adults", try people.filter(adults).map(\.name) == ["Ada", "Alan", "Grace"])
	check("compound predicate", try people.filter(aNames).map(\.name) == ["Ada"])
	check("optional chaining", try people.filter(withCity).map(\.name) == ["Grace", "Linus"])
	check("evaluate", try adults.evaluate(people[3]) == false)
	let double = #Expression<Int, Int> { $0 * 2 }
	check("#Expression", try double.evaluate(21) == 42)
} catch {
	check("predicate evaluation", false, "\(error)")
}

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
