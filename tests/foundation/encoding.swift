// FoundationEssentials encoders: a nested Codable struct (arrays, optionals, a dictionary, Date,
// Data, URL, UUID) through JSONEncoder/JSONDecoder, PropertyListEncoder XML and binary, and a
// JSONDecoder error for bad input. Prints one line per check, then PASS and exits 0, or FAIL and 1.
import FoundationEssentials
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

struct Pet: Codable, Equatable {
	var name: String
	var legs: Int
}

struct Person: Codable, Equatable {
	var name: String
	var age: Int
	var height: Double
	var nickname: String?
	var pets: [Pet]
	var scores: [String: Int]
	var born: Date
	var blob: Data
	var home: URL
	var id: UUID
}

let person = Person(
	name: "Zoë Ünïcode ✓", age: 42, height: 1.85, nickname: nil,
	pets: [Pet(name: "Rex", legs: 4), Pet(name: "Tweety", legs: 2)],
	scores: ["math": 9, "art": 7],
	born: Date(timeIntervalSince1970: 1_000_000_000), blob: Data([0, 1, 2, 254, 255]),
	home: URL(string: "https://example.com/a%20b?q=1")!,
	id: UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!)

do {
	let encoder = JSONEncoder()
	encoder.outputFormatting = [.sortedKeys]
	let json = try encoder.encode(person)
	let text = String(decoding: json, as: UTF8.self)
	print("json: \(text)")
	check("JSON has sorted keys", text.hasPrefix("{\"age\":42,"), text)
	check("JSON omits nil", !text.contains("nickname"), text)
	let back = try JSONDecoder().decode(Person.self, from: json)
	check("JSON round trip", back == person, "\(back)")

	encoder.dateEncodingStrategy = .iso8601
	let isoText = String(decoding: try encoder.encode(["d": person.born]), as: UTF8.self)
	check("JSON .iso8601 date", isoText == "{\"d\":\"2001-09-09T01:46:40Z\"}", isoText)
} catch {
	check("JSON", false, "\(error)")
}

do {
	_ = try JSONDecoder().decode(Person.self, from: Data("{\"name\": 1}".utf8))
	check("JSON type mismatch throws", false, "no error")
} catch DecodingError.typeMismatch {
	check("JSON type mismatch throws", true)
} catch {
	check("JSON type mismatch throws", false, "\(error)")
}

for format in [PropertyListDecoder.PropertyListFormat.xml, .binary] {
	do {
		let encoder = PropertyListEncoder()
		encoder.outputFormat = format
		let plist = try encoder.encode(person)
		var decodedFormat = PropertyListDecoder.PropertyListFormat.openStep
		let back = try PropertyListDecoder().decode(Person.self, from: plist, format: &decodedFormat)
		check("plist \(format) round trip", back == person && decodedFormat == format, "\(back)")
		if format == .binary {
			check("binary plist magic", plist.starts(with: Array("bplist00".utf8)))
		} else {
			check("XML plist text", String(decoding: plist, as: UTF8.self).contains("<key>pets</key>"))
		}
	} catch {
		check("plist \(format)", false, "\(error)")
	}
}

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
