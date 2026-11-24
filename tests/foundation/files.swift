// FileManager on the RenkuOS file system, in a fresh directory under the temporary directory:
// create directories, write and read a file (Data and String), attributes (size, type,
// modification date, permissions), contentsOfDirectory, subpathsOfDirectory, copy, move, symbolic links,
// remove, fileExists, and the errors for a missing file. Removes its directory at the end.
// Prints one line per check, then PASS and exits 0, or FAIL and 1.
import FoundationEssentials
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

let fm = FileManager.default
let tmp = fm.temporaryDirectory
print("temporaryDirectory: \(tmp.path())")
print("homeDirectoryForCurrentUser: \(fm.homeDirectoryForCurrentUser.path())")
print("currentDirectoryPath: \(fm.currentDirectoryPath)")
check("home is /boot/home", fm.homeDirectoryForCurrentUser.path() == "/boot/home/", fm.homeDirectoryForCurrentUser.path())

let dir = tmp.appending(path: "foundation-files-\(UUID().uuidString)")
do {
	var isDir: Bool = false
	check("temporaryDirectory exists", fm.fileExists(atPath: tmp.path(), isDirectory: &isDir) && isDir)
	try fm.createDirectory(at: dir.appending(path: "sub/deeper"), withIntermediateDirectories: true)
	check("createDirectory with intermediates", fm.fileExists(atPath: dir.appending(path: "sub/deeper").path(), isDirectory: &isDir) && isDir)

	let file = dir.appending(path: "hello.txt")
	let payload = Data("Hello from RenkuOS\n".utf8)
	let before = Date()
	try payload.write(to: file)
	check("read back Data", try Data(contentsOf: file) == payload)
	try "Grüße\n".write(to: dir.appending(path: "sub/utf8.txt"), atomically: true, encoding: .utf8)
	check("read back String", try String(contentsOf: dir.appending(path: "sub/utf8.txt"), encoding: .utf8) == "Grüße\n")
	check("fileExists", fm.fileExists(atPath: file.path()) && !fm.fileExists(atPath: dir.appending(path: "nope").path()))

	let attrs = try fm.attributesOfItem(atPath: file.path())
	let size = attrs[.size] as? UInt
	let modified = attrs[.modificationDate] as? Date
	print("attributes: size \(size.map(String.init) ?? "nil"), modified \(modified.map { "\($0)" } ?? "nil"), type \(attrs[.type].map { "\($0)" } ?? "nil"), permissions \(attrs[.posixPermissions].map { "\($0)" } ?? "nil")")
	check("size attribute", size == UInt(payload.count), "\(String(describing: size))")
	check("type attribute", attrs[.type] as? FileAttributeType == .typeRegular)
	// The VM clock and the file system's timestamps share a source; allow 5 s either way.
	check("modificationDate attribute", modified.map { abs($0.timeIntervalSince(before)) < 5 } ?? false, "\(String(describing: modified)) vs \(before)")
	try fm.setAttributes([.posixPermissions: 0o600, .modificationDate: Date(timeIntervalSince1970: 1_000_000_000)], ofItemAtPath: file.path())
	let attrs2 = try fm.attributesOfItem(atPath: file.path())
	check("set posixPermissions", (attrs2[.posixPermissions] as? UInt) == 0o600, "\(String(describing: attrs2[.posixPermissions]))")
	check("set modificationDate", (attrs2[.modificationDate] as? Date)?.timeIntervalSince1970 == 1_000_000_000, "\(String(describing: attrs2[.modificationDate]))")
	check("directory type", try fm.attributesOfItem(atPath: dir.path())[.type] as? FileAttributeType == .typeDirectory)

	let listing = try fm.contentsOfDirectory(atPath: dir.path()).sorted()
	check("contentsOfDirectory", listing == ["hello.txt", "sub"], "\(listing)")
	let subpaths = try fm.subpathsOfDirectory(atPath: dir.path()).sorted()
	check("subpathsOfDirectory", subpaths == ["hello.txt", "sub", "sub/deeper", "sub/utf8.txt"], "\(subpaths)")

	let copy = dir.appending(path: "copy.txt")
	try fm.copyItem(at: file, to: copy)
	check("copyItem", try Data(contentsOf: copy) == payload)
	let moved = dir.appending(path: "sub/moved.txt")
	try fm.moveItem(at: copy, to: moved)
	check("moveItem", fm.fileExists(atPath: moved.path()) && !fm.fileExists(atPath: copy.path()))

	let link = dir.appending(path: "link")
	try fm.createSymbolicLink(atPath: link.path(), withDestinationPath: "hello.txt")
	check("destinationOfSymbolicLink", try fm.destinationOfSymbolicLink(atPath: link.path()) == "hello.txt")
	check("read through link", try Data(contentsOf: link) == payload)

	try fm.removeItem(at: moved)
	check("removeItem file", !fm.fileExists(atPath: moved.path()))
	do {
		_ = try Data(contentsOf: dir.appending(path: "missing"))
		check("missing file throws", false, "no error")
	} catch let error as CocoaError {
		check("missing file throws fileReadNoSuchFile", error.code == .fileReadNoSuchFile, "\(error)")
	}
	do {
		try fm.createDirectory(at: dir, withIntermediateDirectories: false)
		check("existing directory throws", false, "no error")
	} catch let error as CocoaError {
		check("existing directory throws fileWriteFileExists", error.code == .fileWriteFileExists, "\(error)")
	}
} catch {
	check("file operations", false, "\(error)")
}
try? fm.removeItem(at: dir)
check("removeItem directory tree", !fm.fileExists(atPath: dir.path()))

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
