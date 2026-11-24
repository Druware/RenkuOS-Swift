// FoundationEssentials value types: Data (base64 both ways, ranges, append, search), UUID
// (random, parsing, bytes), URL (parsing, components, relative resolution, file URLs,
// URLComponents) and String encodings (UTF-8, UTF-16 both byte orders, ASCII, Latin-1).
// Prints one line per check, then PASS and exits 0, or FAIL and 1.
import FoundationEssentials
import Glibc

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

// Data
var data = Data("Hello, Haiku!".utf8)
check("base64 encode", data.base64EncodedString() == "SGVsbG8sIEhhaWt1IQ==", data.base64EncodedString())
check("base64 decode", Data(base64Encoded: "SGVsbG8sIEhhaWt1IQ==") == data)
check("base64 rejects junk", Data(base64Encoded: "@@@") == nil)
check("subdata range", String(decoding: data[7..<12], as: UTF8.self) == "Haiku")
let slice = data[7...]
check("slice keeps indices", slice.startIndex == 7 && slice.first == UInt8(ascii: "H"))
data.append(contentsOf: [0x20, 0x21])
data.append(Data(" ok".utf8))
check("append", data.count == 18 && data.suffix(3) == Data(" ok".utf8), "\(data.count)")
check("range(of:)", data.range(of: Data("Haiku".utf8)) == 7..<12)
data.replaceSubrange(0..<5, with: Data("Howdy".utf8))
check("replaceSubrange", data.starts(with: Data("Howdy,".utf8)))
let big = Data(repeating: 0xAB, count: 1 << 20)
check("1 MiB Data", big.count == 1 << 20 && big.allSatisfy { $0 == 0xAB })

// UUID
let a = UUID(), b = UUID()
check("random UUIDs differ", a != b)
check("UUID version 4", a.uuidString.count == 36 && Array(a.uuidString)[14] == "4", a.uuidString)
let fixed = UUID(uuidString: "e621e1f8-c36c-495a-93fc-0c247a3e6e5f")
check("UUID parse", fixed?.uuidString == "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")
check("UUID bytes", fixed?.uuid.0 == 0xE6 && fixed?.uuid.15 == 0x5F)
check("UUID rejects junk", UUID(uuidString: "not-a-uuid") == nil)

// URL
let url = URL(string: "https://user:pw@example.com:8443/a/b/c.txt?x=1&y=two#frag")!
check("scheme", url.scheme == "https")
check("host", url.host() == "example.com")
check("port", url.port == 8443)
check("path", url.path() == "/a/b/c.txt", url.path())
check("query", url.query() == "x=1&y=two")
check("fragment", url.fragment() == "frag")
check("lastPathComponent", url.lastPathComponent == "c.txt")
check("pathExtension", url.pathExtension == "txt")
let base = URL(string: "http://a/b/c/d;p?q")!
for (rel, want) in [("g", "http://a/b/c/g"), ("../g", "http://a/b/g"), ("/g", "http://a/g"),
                    ("?y", "http://a/b/c/d;p?y"), ("../../../g", "http://a/g"), ("//h/x", "http://h/x")] {
	let got = URL(string: rel, relativeTo: base)?.absoluteString
	check("resolve \(rel)", got == want, got ?? "nil")
}
let file = URL(filePath: "/boot/home/some dir/file.txt")
check("file URL", file.absoluteString == "file:///boot/home/some%20dir/file.txt", file.absoluteString)
check("file URL path", file.path(percentEncoded: false) == "/boot/home/some dir/file.txt")
check("appending", URL(filePath: "/tmp/").appending(path: "x/y").path() == "/tmp/x/y")
check("deletingLastPathComponent", file.deletingLastPathComponent().path() == "/boot/home/some%20dir/")
var components = URLComponents()
components.scheme = "https"
components.host = "example.org"
components.path = "/search"
components.queryItems = [URLQueryItem(name: "q", value: "a b&c"), URLQueryItem(name: "n", value: "1")]
check("URLComponents", components.string == "https://example.org/search?q=a%20b%26c&n=1", components.string ?? "nil")
check("invalid URL", URL(string: "http://[::1") == nil)

// String encodings
let text = "Grüße, 世界 🙂"
let utf8 = text.data(using: .utf8)!
check("UTF-8 bytes", utf8.count == 20, "\(utf8.count)")
check("UTF-8 decode", String(data: utf8, encoding: .utf8) == text)
let utf16 = text.data(using: .utf16)!
check("UTF-16 with BOM", utf16.count == 2 + 2 * text.utf16.count, "\(utf16.count)")
check("UTF-16 decode", String(data: utf16, encoding: .utf16) == text)
let le = text.data(using: .utf16LittleEndian)!, be = text.data(using: .utf16BigEndian)!
check("UTF-16LE/BE", le.count == 2 * text.utf16.count && le[0] == 0x47 && le[1] == 0 && be[0] == 0 && be[1] == 0x47)
check("UTF-16BE decode", String(data: be, encoding: .utf16BigEndian) == text)
check("ASCII refuses non-ASCII", text.data(using: .ascii) == nil)
check("ASCII lossy", "Grüße".data(using: .ascii, allowLossyConversion: true)?.count == 5)
check("Latin-1", "Grüße".data(using: .isoLatin1) == Data([0x47, 0x72, 0xFC, 0xDF, 0x65]))
check("invalid UTF-8", String(data: Data([0xFF, 0xFE, 0x41]), encoding: .utf8) == nil)

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
