// ProcessInfo on RenkuOS, sanity-checked: arguments (run.sh passes "alpha" "beta gamma"),
// environment (HOME, and FOUNDATION_TEST=1 set by run.sh), process name and identifier,
// processorCount and activeProcessorCount against sysconf(), physicalMemory against
// sysconf(_SC_PHYS_PAGES), hostName against gethostname(), operatingSystemVersionString against
// uname(), systemUptime, globallyUniqueString. Prints the values, one line per check, then PASS
// and exits 0, or FAIL and 1.
import FoundationEssentials
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

let info = ProcessInfo.processInfo
print("arguments: \(info.arguments)")
print("processName: \(info.processName), processIdentifier: \(info.processIdentifier)")
print("processorCount: \(info.processorCount), activeProcessorCount: \(info.activeProcessorCount)")
print("physicalMemory: \(info.physicalMemory)")
print("hostName: \(info.hostName)")
print("operatingSystemVersionString: \(info.operatingSystemVersionString)")
print("operatingSystemVersion: \(info.operatingSystemVersion)")
print("systemUptime: \(info.systemUptime)")
print("globallyUniqueString: \(info.globallyUniqueString)")
print("userName: \(info.userName), fullUserName: \(info.fullUserName)")

check("arguments", Array(info.arguments.dropFirst()) == ["alpha", "beta gamma"], "\(info.arguments)")
check("argv[0] names the program", info.arguments.first?.hasSuffix("process") == true)
check("processName", info.processName == "process", info.processName)
check("processIdentifier", info.processIdentifier == getpid())
check("environment HOME", info.environment["HOME"] == "/boot/home", "\(String(describing: info.environment["HOME"]))")
check("environment FOUNDATION_TEST", info.environment["FOUNDATION_TEST"] == "1")
check("environment has PATH", info.environment["PATH"]?.isEmpty == false)

check("processorCount", info.processorCount >= 1 && info.processorCount == Int(sysconf(Int32(_SC_NPROCESSORS_CONF))), "\(info.processorCount)")
check("activeProcessorCount", info.activeProcessorCount >= 1 && info.activeProcessorCount <= info.processorCount, "\(info.activeProcessorCount)")
let pages = UInt64(sysconf(Int32(_SC_PHYS_PAGES))) * UInt64(sysconf(Int32(_SC_PAGESIZE)))
check("physicalMemory", info.physicalMemory == pages && info.physicalMemory > 256 << 20, "\(info.physicalMemory) vs \(pages)")

var host = [CChar](repeating: 0, count: 256)
gethostname(&host, host.count)
check("hostName", !info.hostName.isEmpty && info.hostName == String(cString: host), info.hostName)

var uts = utsname()
uname(&uts)
let release = withUnsafePointer(to: &uts.release.0) { String(cString: $0) }
check("operatingSystemVersionString", info.operatingSystemVersionString == "Haiku \(release)", info.operatingSystemVersionString)

check("systemUptime", info.systemUptime > 0)
let u1 = info.globallyUniqueString, u2 = info.globallyUniqueString
check("globallyUniqueString", u1 != u2 && u1.contains("-\(getpid())-"), "\(u1) \(u2)")
check("userName", !info.userName.isEmpty)

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
