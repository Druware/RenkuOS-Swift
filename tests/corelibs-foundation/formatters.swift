// NumberFormatter and DateFormatter (CFNumberFormatter and CFDateFormatter on the bundled ICU) with
// en_US and de_DE, in both directions, at UTC; NSLocale display names and keys. Prints one line per
// check, then PASS and exits 0, or FAIL and 1.
import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

// ICU uses U+202F/U+00A0 as some separators; compare with plain spaces.
func plain(_ s: String?) -> String { (s ?? "nil").replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{A0}", with: " ") }

for (id, decimal, currency, percent) in [
	("en_US", "1,234,567.891", "$1,234.50", "42%"),
	("de_DE", "1.234.567,891", "1.234,50 €", "42 %"),
] {
	let nf = NumberFormatter()
	nf.locale = Locale(identifier: id)
	nf.numberStyle = .decimal
	nf.maximumFractionDigits = 3
	check("\(id) decimal", plain(nf.string(from: 1234567.891)) == decimal, plain(nf.string(from: 1234567.891)))
	check("\(id) parse decimal", nf.number(from: decimal)?.doubleValue == 1234567.891, "\(String(describing: nf.number(from: decimal)))")
	nf.numberStyle = .currency
	nf.currencyCode = id == "en_US" ? "USD" : "EUR"
	check("\(id) currency", plain(nf.string(from: 1234.5)) == currency, plain(nf.string(from: 1234.5)))
	nf.numberStyle = .percent
	check("\(id) percent", plain(nf.string(from: 0.42)) == percent, plain(nf.string(from: 0.42)))
}

let utc = TimeZone(identifier: "UTC")!
let date = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14 22:13:20 UTC
for (id, medium, long, weekday) in [
	("en_US", "Nov 14, 2023 at 10:13:20 PM", "November 14, 2023", "Tuesday"),
	("de_DE", "14.11.2023, 22:13:20", "14. November 2023", "Dienstag"),
] {
	let df = DateFormatter()
	df.locale = Locale(identifier: id)
	df.timeZone = utc
	df.dateStyle = .medium
	df.timeStyle = .medium
	check("\(id) medium date+time", plain(df.string(from: date)) == medium, plain(df.string(from: date)))
	df.dateStyle = .long
	df.timeStyle = .none
	check("\(id) long date", df.string(from: date) == long, df.string(from: date))
	df.dateFormat = "EEEE"
	check("\(id) weekday", df.string(from: date) == weekday, df.string(from: date))
	df.dateFormat = "yyyy-MM-dd HH:mm:ss"
	check("\(id) parse", df.date(from: "2023-11-14 22:13:20") == date, "\(String(describing: df.date(from: "2023-11-14 22:13:20")))")
}

let de = Locale(identifier: "de_DE")
check("NSLocale display name", de.localizedString(forLanguageCode: "en") == "Englisch", "\(String(describing: de.localizedString(forLanguageCode: "en")))")
check("NSLocale decimal separator", (de as NSLocale).object(forKey: .decimalSeparator) as? String == ",")

let iso = ISO8601DateFormatter()
check("ISO8601DateFormatter", iso.string(from: date) == "2023-11-14T22:13:20Z", iso.string(from: date))

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
