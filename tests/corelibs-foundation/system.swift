// Process, Pipe, FileHandle, Bundle, Host and ProcessInfo from swift-corelibs-foundation on
// RenkuOS: /bin/echo hello through a Pipe (output and termination status), a failing /bin/sh exit
// status, FileHandle writes, reads, seeks and readToEnd in a temporary file, Bundle.main's paths,
// Host.current().name against gethostname(), ProcessInfo basics and the user's application support
// directory. Prints one line per check, then PASS and exits 0, or FAIL and 1.
import Foundation
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

// Process with a Pipe.
do {
	let p = Process()
	p.executableURL = URL(fileURLWithPath: "/bin/echo")
	p.arguments = ["hello"]
	let pipe = Pipe()
	p.standardOutput = pipe
	try p.run()
	let data = pipe.fileHandleForReading.readDataToEndOfFile()
	p.waitUntilExit()
	let out = String(decoding: data, as: UTF8.self)
	check("echo output", out == "hello\n", out.debugDescription)
	check("echo terminationStatus", p.terminationStatus == 0, "\(p.terminationStatus)")
	check("echo terminationReason", p.terminationReason == .exit)
	check("echo processIdentifier", p.processIdentifier > 0)

	let q = Process()
	q.executableURL = URL(fileURLWithPath: "/bin/sh")
	q.arguments = ["-c", "echo err >&2; exit 3"]
	let errPipe = Pipe()
	q.standardError = errPipe
	try q.run()
	q.waitUntilExit()
	let err = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
	check("sh exit status 3", q.terminationStatus == 3, "\(q.terminationStatus)")
	check("sh stderr", err == "err\n", err.debugDescription)
} catch {
	check("Process", false, "\(error)")
}

// FileHandle.
let path = NSTemporaryDirectory() + "corelibs-fh-\(getpid())"
do {
	check("createFile", FileManager.default.createFile(atPath: path, contents: nil))
	let w = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
	try w.write(contentsOf: Data("line one\n".utf8))
	w.write("line two\n".data(using: .utf8)!)
	let offset = try w.offset()
	check("offset after writes", offset == 18, "\(offset)")
	try w.close()

	let r = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
	let first = try r.read(upToCount: 4)
	check("read(upToCount:)", first == Data("line".utf8))
	try r.seek(toOffset: 9)
	let rest = try r.readToEnd()
	check("seek + readToEnd", rest == Data("line two\n".utf8), "\(String(describing: rest))")
	check("read at end is empty", try r.read(upToCount: 1) == nil || r.availableData.isEmpty)
	try r.close()

	let u = try FileHandle(forUpdating: URL(fileURLWithPath: path))
	try u.seekToEnd()
	try u.write(contentsOf: Data("three".utf8))
	try u.truncate(atOffset: 4)
	try u.close()
	check("update + truncate", FileManager.default.contents(atPath: path) == Data("line".utf8))
	try FileManager.default.removeItem(atPath: path)
} catch {
	check("FileHandle", false, "\(error)")
}

// Bundle.main.
let exe = Bundle.main.executablePath ?? ""
print("Bundle.main.bundlePath: \(Bundle.main.bundlePath)")
print("Bundle.main.executablePath: \(exe)")
print("Bundle.main.resourcePath: \(Bundle.main.resourcePath ?? "nil")")
check("executablePath is absolute and ours", exe.hasPrefix("/") && exe.hasSuffix("/system"), exe)
check("bundlePath is the executable's directory", Bundle.main.bundlePath == (exe as NSString).deletingLastPathComponent, Bundle.main.bundlePath)
check("bundleURL", Bundle.main.bundleURL.path == Bundle.main.bundlePath)

// Host.
var host = [CChar](repeating: 0, count: 256)
gethostname(&host, host.count)
let hostName = Host.current().name ?? ""
print("Host.current().name: \(hostName), addresses: \(Host.current().addresses)")
check("Host.current().name", !hostName.isEmpty && hostName.hasPrefix(String(cString: host)), hostName)

// ProcessInfo.
let info = ProcessInfo.processInfo
print("ProcessInfo: \(info.processName) pid \(info.processIdentifier), \(info.operatingSystemVersionString), \(info.processorCount) CPUs")
check("processName", info.processName == "system", info.processName)
check("processIdentifier", info.processIdentifier == getpid())
check("HOME", info.environment["HOME"] == "/boot/home", "\(String(describing: info.environment["HOME"]))")
check("homeDirectoryForCurrentUser", FileManager.default.homeDirectoryForCurrentUser.path == "/boot/home", FileManager.default.homeDirectoryForCurrentUser.path)
check("NSTemporaryDirectory", NSTemporaryDirectory().hasPrefix("/"), NSTemporaryDirectory())
let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.path ?? ""
print("applicationSupportDirectory: \(support)")
check("applicationSupportDirectory in HOME", support.hasPrefix("/boot/home/"), support)
check("processorCount", info.processorCount >= 1)

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
