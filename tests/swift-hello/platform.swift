// Checks the platform pieces Foundation and libdispatch's overlay need on Haiku: the errno
// constants (spelled out in ErrnoConstants.swift, Clang cannot import <Errors.h>'s macros),
// POSIXErrorCode, CLongDouble, the executable path and an async @main without
// `import _Concurrency` (scripts/swiftc-haiku.sh imports it). Needs -parse-as-library.
// Usage: platform <absolute path of this executable>
// Prints PASS and exits 0, or FAIL and exits 1.
import Glibc

// CommandLine.executablePath is not public API in 6.4.3; this is the stdlib's internal hook.
@_silgen_name("_swift_stdlib_executablePathCString")
func executablePathCString() -> ContiguousArray<CChar>?

// Every constant in ErrnoConstants.swift; each maps to the POSIXErrorCode case of its name.
let allErrno: [(String, Int32)] = [
	("E2BIG", E2BIG), ("EACCES", EACCES), ("EADDRINUSE", EADDRINUSE),
	("EADDRNOTAVAIL", EADDRNOTAVAIL), ("EAFNOSUPPORT", EAFNOSUPPORT), ("EAGAIN", EAGAIN),
	("EALREADY", EALREADY), ("EBADF", EBADF), ("EBADMSG", EBADMSG), ("EBUSY", EBUSY),
	("ECANCELED", ECANCELED), ("ECHILD", ECHILD), ("ECONNABORTED", ECONNABORTED),
	("ECONNREFUSED", ECONNREFUSED), ("ECONNRESET", ECONNRESET), ("EDEADLK", EDEADLK),
	("EDESTADDRREQ", EDESTADDRREQ), ("EDOM", EDOM), ("EDQUOT", EDQUOT), ("EEXIST", EEXIST),
	("EFAULT", EFAULT), ("EFBIG", EFBIG), ("EFPOS", EFPOS), ("EHOSTDOWN", EHOSTDOWN),
	("EHOSTUNREACH", EHOSTUNREACH), ("EIDRM", EIDRM), ("EILSEQ", EILSEQ),
	("EINPROGRESS", EINPROGRESS), ("EINTR", EINTR), ("EINVAL", EINVAL), ("EIO", EIO),
	("EISCONN", EISCONN), ("EISDIR", EISDIR), ("ELOOP", ELOOP), ("EMFILE", EMFILE),
	("EMLINK", EMLINK), ("EMSGSIZE", EMSGSIZE), ("EMULTIHOP", EMULTIHOP),
	("ENAMETOOLONG", ENAMETOOLONG), ("ENETDOWN", ENETDOWN), ("ENETRESET", ENETRESET),
	("ENETUNREACH", ENETUNREACH), ("ENFILE", ENFILE), ("ENOATTR", ENOATTR), ("ENOBUFS", ENOBUFS),
	("ENODATA", ENODATA), ("ENODEV", ENODEV), ("ENOENT", ENOENT), ("ENOEXEC", ENOEXEC),
	("ENOLCK", ENOLCK), ("ENOLINK", ENOLINK), ("ENOMEM", ENOMEM), ("ENOMSG", ENOMSG),
	("ENOPROTOOPT", ENOPROTOOPT), ("ENOSPC", ENOSPC), ("ENOSR", ENOSR), ("ENOSTR", ENOSTR),
	("ENOSYS", ENOSYS), ("ENOTCONN", ENOTCONN), ("ENOTDIR", ENOTDIR), ("ENOTEMPTY", ENOTEMPTY),
	("ENOTRECOVERABLE", ENOTRECOVERABLE), ("ENOTSOCK", ENOTSOCK), ("ENOTSUP", ENOTSUP),
	("ENOTTY", ENOTTY), ("ENXIO", ENXIO), ("EOPNOTSUPP", EOPNOTSUPP), ("EOVERFLOW", EOVERFLOW),
	("EOWNERDEAD", EOWNERDEAD), ("EPERM", EPERM), ("EPFNOSUPPORT", EPFNOSUPPORT), ("EPIPE", EPIPE),
	("EPROTO", EPROTO), ("EPROTONOSUPPORT", EPROTONOSUPPORT), ("EPROTOTYPE", EPROTOTYPE),
	("ERANGE", ERANGE), ("EROFS", EROFS), ("ESHUTDOWN", ESHUTDOWN), ("ESIGPARM", ESIGPARM),
	("ESOCKTNOSUPPORT", ESOCKTNOSUPPORT), ("ESPIPE", ESPIPE), ("ESRCH", ESRCH), ("ESTALE", ESTALE),
	("ETIME", ETIME), ("ETIMEDOUT", ETIMEDOUT), ("ETXTBSY", ETXTBSY), ("EWOULDBLOCK", EWOULDBLOCK),
	("EXDEV", EXDEV),
]

func strerrorString(_ e: Int32) -> String { String(cString: strerror(e)) }

func square(_ n: Int) async -> Int { n * n }

@main
struct Platform {
	static func main() async {
		var failures = 0
		func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
			print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
			if !ok { failures += 1 }
		}

		// Values from <Errors.h>: B_GENERAL_ERROR_BASE is INT_MIN, B_STORAGE_ERROR_BASE +0x6000.
		check("EINTR value", EINTR == Int32.min + 10, "\(EINTR)")
		check("ENOENT value", ENOENT == Int32.min + 0x6000 + 3, "\(ENOENT)")
		check("ENOMEM value", ENOMEM == Int32.min, "\(ENOMEM)")
		check("EWOULDBLOCK == EAGAIN", EWOULDBLOCK == EAGAIN)
		for (e, text) in [(EINTR, "Interrupted system call"), (ENOENT, "No such file or directory"),
				(EINVAL, "Invalid Argument"), (ENOMEM, "Out of memory"),
				(EAGAIN, "Operation would block"), (ENOSYS, "Function not implemented")] {
			check("strerror(\(e))", strerrorString(e) == text, strerrorString(e))
		}

		var buffer = [CChar](repeating: 0, count: 128)
		var bad: [String] = []
		for (name, e) in allErrno {
			let caseName = name == "EWOULDBLOCK" ? "EAGAIN" : name
			// strerror_r fails with EINVAL for a code libroot does not know.
			if strerror_r(e, &buffer, buffer.count) != 0 { bad.append("\(name): no strerror_r") }
			if let code = POSIXErrorCode(rawValue: e) {
				if "\(code)" != caseName || code.rawValue != e { bad.append("\(name) -> \(code)") }
			} else {
				bad.append("\(name): no POSIXErrorCode")
			}
		}
		check("\(allErrno.count) errno constants known to strerror_r, POSIXErrorCode round trip",
			bad.isEmpty, "\(bad)")
		check("POSIXErrorCode.EWOULDBLOCK", POSIXErrorCode.EWOULDBLOCK == .EAGAIN)

		let fd = open("/nonexistent-swift-platform-test", O_RDONLY)
		let openErrno = errno
		check("open() of a missing file sets ENOENT", fd == -1 && openErrno == ENOENT,
			"fd \(fd) errno \(openErrno) (\(strerrorString(openErrno)))")
		check("POSIXErrorCode(rawValue: errno)", POSIXErrorCode(rawValue: openErrno) == .ENOENT)

#if arch(x86_64) || arch(i386)
		check("MemoryLayout<CLongDouble>.size", MemoryLayout<CLongDouble>.size == 16,
			"\(MemoryLayout<CLongDouble>.size)")
#else
		// As on Linux/arm64: long double is IEEE binary128 and Swift has no Float128 yet.
		print("skip CLongDouble: not defined on this architecture")
#endif

		let path = executablePathCString().map { $0.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } }
		let expected = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "<no argument>"
		check("executable path", path == expected, "\(path ?? "nil"), expected \(expected)")

		await Task.yield()
		async let a = square(6)
		check("async main without import _Concurrency", await a == 36)

		print(failures == 0 ? "PASS" : "FAIL")
		exit(failures == 0 ? 0 : 1)
	}
}
