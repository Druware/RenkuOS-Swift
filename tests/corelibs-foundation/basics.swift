// swift-corelibs-foundation's Foundation on RenkuOS: NSString and String bridging (with CF's
// ICU-based locale-aware case mapping and comparison), NSNumber, NSArray and NSDictionary,
// JSONSerialization (both ways), NSRegularExpression and NotificationCenter. Prints one line per
// check, then PASS and exits 0, or FAIL and 1.
import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

// NSString <-> String
let ns = NSString(string: "Grüße, RenkuOS")
let s = ns as String
check("NSString to String", s == "Grüße, RenkuOS", s)
check("NSString length is UTF-16", ns.length == 14, "\(ns.length)")
check("String to NSString", ("abc" as NSString).uppercased == "ABC")
check("NSString range(of:)", ns.range(of: "Renku").location == 7, "\(ns.range(of: "Renku"))")
check("NSString components", ns.components(separatedBy: ", ") == ["Grüße", "RenkuOS"])
check("NSString(format:)", NSString(format: "%d-%@-%.2f", 42, "x", 1.5) as String == "42-x-1.50")
check("NSString substring", ns.substring(with: NSRange(location: 0, length: 5)) == "Grüße")
check("String.appendingPathComponent", ("/boot/home" as NSString).appendingPathComponent("x") == "/boot/home/x")
check("NSString caseInsensitiveCompare", ns.caseInsensitiveCompare("grüße, renkuos") == .orderedSame)
check("localizedCaseInsensitiveCompare", "straße".localizedCaseInsensitiveCompare("STRASSE") == .orderedSame)
check("uppercased(with: tr_TR)", ("istanbul" as NSString).uppercased(with: Locale(identifier: "tr_TR")) == "İSTANBUL")
check("localizedStandardCompare", "file10".localizedStandardCompare("file9") == .orderedDescending)

// NSNumber
let n = NSNumber(value: 42)
check("NSNumber intValue", n.intValue == 42)
check("NSNumber doubleValue", NSNumber(value: 2.5).doubleValue == 2.5)
check("NSNumber bool", NSNumber(value: true).boolValue && (NSNumber(value: true) as? Bool) == true)
check("NSNumber compare", NSNumber(value: 1).compare(NSNumber(value: 2.5)) == .orderedAscending)
check("NSNumber bridging", (n as? Int) == 42 && (NSNumber(value: 300) as? UInt8) == nil)

// NSArray, NSDictionary
let array = NSMutableArray(array: [3, 1, 2])
array.add(0)
let sorted = array.sortedArray { ($0 as! NSNumber).compare($1 as! NSNumber) }
check("NSArray sorted", (sorted as? [Int]) == [0, 1, 2, 3], "\(sorted)")
check("NSArray bridging", (array as? [Int]) == [3, 1, 2, 0])
let dict = NSMutableDictionary()
dict["a"] = 1
dict["b"] = "two"
check("NSDictionary count", dict.count == 2)
check("NSDictionary lookup", (dict["b"] as? String) == "two" && (dict["a"] as? Int) == 1)
let swiftDict = dict as? [String: Any]
check("NSDictionary bridging", swiftDict?.keys.sorted() == ["a", "b"])

// JSONSerialization
let json = #"{"name":"RenkuOS","arch":"arm64","ports":[80,443],"ok":true,"pi":3.25,"none":null}"#
do {
	let obj = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
	check("JSON parse string", obj?["name"] as? String == "RenkuOS")
	check("JSON parse array", obj?["ports"] as? [Int] == [80, 443])
	check("JSON parse bool", obj?["ok"] as? Bool == true)
	check("JSON parse double", obj?["pi"] as? Double == 3.25)
	check("JSON parse null", obj?["none"] is NSNull)
	let out = try JSONSerialization.data(withJSONObject: ["b": [1, 2], "a": "x"], options: [.sortedKeys])
	check("JSON write", String(decoding: out, as: UTF8.self) == #"{"a":"x","b":[1,2]}"#, String(decoding: out, as: UTF8.self))
} catch {
	check("JSONSerialization", false, "\(error)")
}

// NSRegularExpression
do {
	let re = try NSRegularExpression(pattern: #"(\w+)@(\w+)\.org"#)
	let text = "mail alice@haiku.org or bob@renku.org"
	let matches = re.matches(in: text, range: NSRange(text.startIndex..., in: text))
	check("regex match count", matches.count == 2, "\(matches.count)")
	if matches.count == 2, let r = Range(matches[1].range(at: 2), in: text) {
		check("regex capture group", text[r] == "renku", String(text[r]))
	}
	let replaced = re.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$2:$1")
	check("regex template", replaced == "mail haiku:alice or renku:bob", replaced)
} catch {
	check("NSRegularExpression", false, "\(error)")
}

// NotificationCenter
let center = NotificationCenter()
let name = Notification.Name("RenkuTest")
var received: [Int] = []
let token = center.addObserver(forName: name, object: nil, queue: nil) { note in
	received.append(note.userInfo?["n"] as? Int ?? -1)
}
center.post(name: name, object: nil, userInfo: ["n": 1])
center.post(name: name, object: nil, userInfo: ["n": 2])
center.removeObserver(token)
center.post(name: name, object: nil, userInfo: ["n": 3])
check("NotificationCenter", received == [1, 2], "\(received)")

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
