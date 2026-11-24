// Number formatting with FoundationInternationalization: IntegerFormatStyle and
// FloatingPointFormatStyle (grouping, precision, rounding, percent, scientific, compact,
// currency) for en_US and de_DE, Decimal, and parsing back. Spaces in formatted output are
// normalized (CLDR uses U+202F and U+00A0).
// Prints one line per check, then PASS and exits 0, or FAIL and 1.
import FoundationEssentials
import FoundationInternationalization
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}
func checkFormat(_ name: String, _ got: String, _ want: String) {
	let plain = String(got.map { $0 == "\u{202F}" || $0 == "\u{00A0}" ? " " : $0 })
	check(name, plain == want, "\"\(got)\" != \"\(want)\"")
}

let enUS = Locale(identifier: "en_US"), deDE = Locale(identifier: "de_DE")
let cases: [(Locale, [String])] = [
	(enUS, ["1,234,567", "-42", "1,234.50", "3.142", "-12.5%", "4.2E1", "1.5M", "€1,234.50", "$0.99", "1234567"]),
	(deDE, ["1.234.567", "-42", "1.234,50", "3,142", "-12,5 %", "4,2E1", "1,5 Mio.", "1.234,50 €", "0,99 $", "1234567"]),
]
for (locale, want) in cases {
	let id = locale.identifier
	checkFormat("\(id) integer grouping", 1_234_567.formatted(.number.locale(locale)), want[0])
	checkFormat("\(id) negative integer", (-42).formatted(IntegerFormatStyle<Int>(locale: locale)), want[1])
	checkFormat("\(id) fraction length", 1234.5.formatted(.number.precision(.fractionLength(2)).locale(locale)), want[2])
	checkFormat("\(id) significant digits", Double.pi.formatted(.number.precision(.significantDigits(4)).locale(locale)), want[3])
	checkFormat("\(id) percent", (-0.125).formatted(.percent.locale(locale)), want[4])
	checkFormat("\(id) scientific", 42.formatted(.number.notation(.scientific).locale(locale)), want[5])
	checkFormat("\(id) compact", 1_500_000.formatted(.number.notation(.compactName).locale(locale)), want[6])
	checkFormat("\(id) EUR", 1234.5.formatted(.currency(code: "EUR").locale(locale)), want[7])
	checkFormat("\(id) USD", 0.99.formatted(.currency(code: "USD").locale(locale)), want[8])
	checkFormat("\(id) no grouping", 1_234_567.formatted(.number.grouping(.never).locale(locale)), want[9])
}
checkFormat("rounding up", 2.5.formatted(.number.rounded(rule: .up, increment: 1).locale(enUS)), "3")
checkFormat("rounding to even", 2.5.formatted(.number.rounded(rule: .toNearestOrEven, increment: 1).locale(enUS)), "2")
checkFormat("Float", Float(0.1).formatted(.number.locale(enUS)), "0.1")
checkFormat("Int8 min", Int8.min.formatted(.number.locale(enUS)), "-128")
checkFormat("UInt64 max", UInt64.max.formatted(.number.locale(enUS)), "18,446,744,073,709,551,615")
checkFormat("Decimal", Decimal(string: "12345.678")!.formatted(.number.locale(deDE)), "12.345,678")
check("Decimal arithmetic", Decimal(string: "0.1")! + Decimal(string: "0.2")! == Decimal(string: "0.3")!)
do {
	check("parse en_US integer", try IntegerFormatStyle<Int>(locale: enUS).parseStrategy.parse("1,234,567") == 1_234_567)
	check("parse de_DE double", try FloatingPointFormatStyle<Double>(locale: deDE).parseStrategy.parse("1.234,5") == 1234.5)
	check("parse rejects junk", (try? IntegerFormatStyle<Int>(locale: enUS).parseStrategy.parse("abc")) == nil)
} catch {
	check("parse", false, "\(error)")
}

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
