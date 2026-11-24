// FoundationNetworking (libcurl) on RenkuOS: URLSession data tasks against a local HTTP server
// (run.sh starts `python3 -m http.server` on 127.0.0.1 in a directory holding hello.txt and passes
// its port): a 200 with the file's body and headers, a 404, and an async data(from:). Also a
// data: URL, which needs no server. Prints one line per check, then PASS and exits 0, or FAIL
// and 1.
import Foundation
import FoundationNetworking
import Dispatch

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

let port = CommandLine.arguments.dropFirst().first ?? "8000"
let base = "http://127.0.0.1:\(port)"
let session = URLSession(configuration: .ephemeral)

func fetch(_ url: String) -> (Data?, HTTPURLResponse?, Error?) {
	let done = DispatchSemaphore(value: 0)
	var result: (Data?, HTTPURLResponse?, Error?) = (nil, nil, nil)
	session.dataTask(with: URL(string: url)!) { data, response, error in
		result = (data, response as? HTTPURLResponse, error)
		done.signal()
	}.resume()
	if done.wait(timeout: .now() + 30) == .timedOut { result.2 = URLError(.timedOut) }
	return result
}

let (data, response, error) = fetch("\(base)/hello.txt")
check("GET hello.txt: no error", error == nil, "\(String(describing: error))")
check("GET hello.txt: status 200", response?.statusCode == 200, "\(String(describing: response?.statusCode))")
check("GET hello.txt: body", data.map { String(decoding: $0, as: UTF8.self) } == "hello from RenkuOS\n", "\(String(describing: data))")
check("GET hello.txt: Content-Length", response?.value(forHTTPHeaderField: "Content-Length") == "19", "\(String(describing: response?.allHeaderFields))")

let (_, missing, missingError) = fetch("\(base)/missing.txt")
check("GET missing.txt: status 404", missing?.statusCode == 404 && missingError == nil, "\(String(describing: missing?.statusCode)) \(String(describing: missingError))")

let (inline, _, inlineError) = fetch("data:text/plain;base64,UmVua3VPUw==")
check("data: URL", inlineError == nil && inline == Data("RenkuOS".utf8), "\(String(describing: inlineError))")

let asyncDone = DispatchSemaphore(value: 0)
Task {
	do {
		let (body, resp) = try await session.data(from: URL(string: "\(base)/hello.txt")!)
		check("async data(from:)", (resp as? HTTPURLResponse)?.statusCode == 200 && body.count == 19, "\(body.count)")
	} catch {
		check("async data(from:)", false, "\(error)")
	}
	asyncDone.signal()
}
check("async task finished", asyncDone.wait(timeout: .now() + 30) == .success)

session.invalidateAndCancel()
print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
