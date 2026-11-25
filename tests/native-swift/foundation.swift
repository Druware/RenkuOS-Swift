// import Foundation: a JSONEncoder/JSONDecoder round trip of a Codable struct, FileManager
// (create a directory, write and read a file, list, remove), and Date().formatted() plus a fixed
// date in ISO 8601. Prints one line per check, then PASS and exits 0, or FAIL and exits 1.
import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

struct Build: Codable, Equatable {
	var name: String
	var cases: [String]
	var seconds: Double
}

do {
	let build = Build(name: "native-swift", cases: ["a", "b", "c"], seconds: 1.5)
	let encoder = JSONEncoder()
	encoder.outputFormatting = [.sortedKeys]
	let data = try encoder.encode(build)
	let json = String(decoding: data, as: UTF8.self)
	print("json: \(json)")
	check("JSONEncoder", json == #"{"cases":["a","b","c"],"name":"native-swift","seconds":1.5}"#, json)
	check("JSONDecoder round trip", try JSONDecoder().decode(Build.self, from: data) == build)

	let fm = FileManager.default
	let dir = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("fm-test")
	try fm.createDirectory(at: dir, withIntermediateDirectories: true)
	let file = dir.appendingPathComponent("build.json")
	try data.write(to: file)
	check("file exists", fm.fileExists(atPath: file.path))
	check("read back", try Data(contentsOf: file) == data)
	check("contentsOfDirectory", try fm.contentsOfDirectory(atPath: dir.path) == ["build.json"])
	try fm.removeItem(at: dir)
	check("removed", !fm.fileExists(atPath: dir.path))
} catch {
	check("no error thrown", false, "\(error)")
}

let now = Date().formatted()
print("Date().formatted(): \(now)")
check("Date().formatted() not empty", !now.isEmpty)
let epoch = Date(timeIntervalSince1970: 0).formatted(.iso8601)
check("ISO 8601", epoch == "1970-01-01T00:00:00Z", epoch)

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
