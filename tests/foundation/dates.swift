// Dates and calendars with FoundationInternationalization (ICU data in lib_FoundationICU.so):
// Date arithmetic, ISO8601FormatStyle formatting and parsing, Date.FormatStyle for en_US and
// de_DE, TimeZone(identifier:) and abbreviations, TimeZone.current (on Haiku the kernel's zone,
// or TZ; run.sh runs this program a second time with TZ=Asia/Tokyo and passes "Asia/Tokyo" as
// the expected identifier), Locale.current, and Calendar(identifier: .gregorian) date components
// and arithmetic across the 2026 DST changes in America/New_York.
// Spaces in formatted output are normalized (CLDR uses U+202F and U+00A0).
// Prints one line per check, then PASS and exits 0, or FAIL and 1.
import FoundationEssentials
import FoundationInternationalization
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}
func plain(_ s: String) -> String {
	String(s.map { $0 == "\u{202F}" || $0 == "\u{00A0}" ? " " : $0 })
}
func checkFormat(_ name: String, _ got: String, _ want: String) {
	check(name, plain(got) == want, "\"\(got)\" != \"\(want)\"")
}

// Date
let epoch = Date(timeIntervalSince1970: 0)
check("Date arithmetic", epoch.addingTimeInterval(86_400).timeIntervalSince1970 == 86_400)
check("Date ordering", Date() > Date(timeIntervalSince1970: 1_700_000_000), "clock: \(Date())")
check("timeIntervalSinceReferenceDate", Date(timeIntervalSinceReferenceDate: 0).timeIntervalSince1970 == 978_307_200)
print("now: \(Date())")

// ISO 8601
let t = Date(timeIntervalSince1970: 1_700_000_000)
checkFormat("ISO8601 format", t.formatted(.iso8601), "2023-11-14T22:13:20Z")
do {
	check("ISO8601 parse", try Date("2023-11-14T22:13:20Z", strategy: .iso8601) == t)
	let frac = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
	let s = Date(timeIntervalSince1970: 1_700_000_000.25).formatted(frac)
	checkFormat("ISO8601 fractional format", s, "2023-11-14T22:13:20.250Z")
	check("ISO8601 fractional round trip", try frac.parse(s).timeIntervalSince1970 == 1_700_000_000.25)
	let offset = Date.ISO8601FormatStyle(timeZone: TimeZone(secondsFromGMT: -5 * 3600)!)
	checkFormat("ISO8601 with offset", t.formatted(offset), "2023-11-14T17:13:20-0500")
	check("ISO8601 parse offset", try offset.parse("2023-11-14T17:13:20-0500") == t)
} catch {
	check("ISO8601 parse", false, "\(error)")
}

// Time zones
guard let ny = TimeZone(identifier: "America/New_York"), let berlin = TimeZone(identifier: "Europe/Berlin") else {
	print("FAIL no ICU time zones")
	exit(1)
}
check("unknown identifier", TimeZone(identifier: "Mars/Olympus_Mons") == nil)
check("GMT", TimeZone(identifier: "GMT")?.secondsFromGMT() == 0)
check("known identifiers", TimeZone.knownTimeZoneIdentifiers.count > 300 && TimeZone.knownTimeZoneIdentifiers.contains("Asia/Tokyo"), "\(TimeZone.knownTimeZoneIdentifiers.count)")
let winter = Date(timeIntervalSince1970: 1_768_478_400) // 2026-01-15 12:00 UTC
let summer = Date(timeIntervalSince1970: 1_784_116_800) // 2026-07-15 12:00 UTC
check("NY winter offset", ny.secondsFromGMT(for: winter) == -5 * 3600 && !ny.isDaylightSavingTime(for: winter))
check("NY summer offset", ny.secondsFromGMT(for: summer) == -4 * 3600 && ny.isDaylightSavingTime(for: summer))
check("Berlin summer offset", berlin.secondsFromGMT(for: summer) == 2 * 3600)
// abbreviation(for:) uses Locale.current (en_001, whose CLDR data has no EST/EDT), as on Linux.
check("NY abbreviation", ny.abbreviation(for: winter) == "GMT-5" && ny.abbreviation(for: summer) == "GMT-4", "\(String(describing: ny.abbreviation(for: winter)))")
check("NY en_US short name", ny.localizedName(for: .shortStandard, locale: Locale(identifier: "en_US")) == "EST")
check("NY de_DE name", ny.localizedName(for: .standard, locale: Locale(identifier: "de_DE")) == "Nordamerikanische Ostküsten-Normalzeit")
check("NY next transition", ny.nextDaylightSavingTimeTransition(after: winter)?.timeIntervalSince1970 == 1_772_953_200, "\(String(describing: ny.nextDaylightSavingTimeTransition(after: winter)))")

let current = TimeZone.current
print("TimeZone.current: \(current.identifier) (\(current.secondsFromGMT()) s), TZ=\(ProcessInfo.processInfo.environment["TZ"] ?? "")")
check("TimeZone.current", TimeZone(identifier: current.identifier) != nil, current.identifier)
if CommandLine.arguments.count > 1 {
	check("TimeZone.current is \(CommandLine.arguments[1])", current.identifier == CommandLine.arguments[1], current.identifier)
}
print("Locale.current: \(Locale.current.identifier)")
check("Locale.current", Locale.current.identifier == "en_001", Locale.current.identifier)

// Date.FormatStyle
let d = Date(timeIntervalSince1970: 1_772_971_200) // 2026-03-08 12:00 UTC, 08:00 EDT
let enUS = Locale(identifier: "en_US"), deDE = Locale(identifier: "de_DE")
checkFormat("en_US long", d.formatted(Date.FormatStyle(date: .long, time: .shortened, locale: enUS, timeZone: ny)), "March 8, 2026 at 8:00 AM")
checkFormat("en_US numeric", d.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: enUS, timeZone: ny)), "3/8/2026")
checkFormat("en_US fields", d.formatted(Date.FormatStyle(locale: enUS, timeZone: ny).weekday(.wide).month(.wide).day().year()), "Sunday, March 8, 2026")
checkFormat("de_DE long", d.formatted(Date.FormatStyle(date: .long, time: .shortened, locale: deDE, timeZone: ny)), "8. März 2026 um 8:00")
checkFormat("de_DE numeric", d.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: deDE, timeZone: ny)), "8.3.2026")
checkFormat("de_DE fields", d.formatted(Date.FormatStyle(locale: deDE, timeZone: ny).weekday(.wide).month(.wide).day().year()), "Sonntag, 8. März 2026")
do {
	let style = Date.FormatStyle(date: .numeric, time: .standard, locale: enUS, timeZone: ny)
	check("Date.FormatStyle parse", try style.parse(d.formatted(style)) == d)
} catch {
	check("Date.FormatStyle parse", false, "\(error)")
}

// Calendar across DST (America/New_York: 2026-03-08 02:00 -> 03:00, 2026-11-01 02:00 -> 01:00)
var cal = Calendar(identifier: .gregorian)
cal.timeZone = ny
cal.locale = enUS
let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .weekday, .timeZone], from: d)
check("components", comps.year == 2026 && comps.month == 3 && comps.day == 8 && comps.hour == 8 && comps.minute == 0 && comps.weekday == 1, "\(comps)")
let beforeSpring = cal.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 12))!
let afterSpring = cal.date(byAdding: .day, value: 1, to: beforeSpring)!
check("spring +1 day keeps 12:00", cal.component(.hour, from: afterSpring) == 12, "\(afterSpring)")
check("spring day is 23 h", afterSpring.timeIntervalSince(beforeSpring) == 23 * 3600, "\(afterSpring.timeIntervalSince(beforeSpring))")
let plus24h = cal.date(byAdding: .hour, value: 24, to: beforeSpring)!
check("spring +24 h is 13:00", cal.component(.hour, from: plus24h) == 13)
check("2:30 does not exist", cal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 2, minute: 30)).map { cal.component(.hour, from: $0) } == 3)
let beforeFall = cal.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 12))!
let afterFall = cal.date(byAdding: .day, value: 1, to: beforeFall)!
check("fall day is 25 h", afterFall.timeIntervalSince(beforeFall) == 25 * 3600, "\(afterFall.timeIntervalSince(beforeFall))")
check("days between", cal.dateComponents([.day], from: beforeSpring, to: afterFall).day == 239)
check("startOfDay", cal.startOfDay(for: afterSpring).timeIntervalSince1970 == 1_772_946_000)
check("range of days in Feb 2028", cal.range(of: .day, in: .month, for: cal.date(from: DateComponents(year: 2028, month: 2, day: 10))!) == 1..<30)
check("isDateInWeekend", cal.isDateInWeekend(d))
let berlinCal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = berlin; return c }()
check("same instant, other zone", berlinCal.component(.hour, from: d) == 13)

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
