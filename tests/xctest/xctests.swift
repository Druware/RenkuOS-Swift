// XCTest cases for tests/xctest/run.sh. Each class is one case, selected on the command line by
// XCTest's own filter (`./xctests XCTests.PassTests`); FailTests must fail.
import Dispatch
import XCTest

final class PassTests: XCTestCase {
	func testEqual() { XCTAssertEqual([1, 2, 3].reduce(0, +), 6) }
	func testThrows() { XCTAssertThrowsError(try { throw CocoaError(.fileNoSuchFile) }()) }
	func testUnwrap() throws { XCTAssertEqual(try XCTUnwrap(Int("42")), 42) }
	static let allTests = [
		("testEqual", testEqual), ("testThrows", testThrows), ("testUnwrap", testUnwrap),
	]
}

/// One passing and one failing test: the run must count 1 failure and exit nonzero.
final class FailTests: XCTestCase {
	func testPasses() { XCTAssertTrue(true) }
	func testFails() { XCTAssertEqual(1 + 1, 3, "deliberate failure") }
	static let allTests = [("testPasses", testPasses), ("testFails", testFails)]
}

/// setUp runs before and tearDown after each test, in order (allTests is run in order).
final class SetUpTests: XCTestCase {
	nonisolated(unsafe) static var tearDowns = 0
	var ready = false
	override func setUp() { ready = true }
	override func tearDown() {
		SetUpTests.tearDowns += 1
		print("tearDown \(SetUpTests.tearDowns)")
	}
	func testFirst() { XCTAssertTrue(ready); XCTAssertEqual(SetUpTests.tearDowns, 0) }
	func testSecond() { XCTAssertTrue(ready); XCTAssertEqual(SetUpTests.tearDowns, 1) }
	static let allTests = [("testFirst", testFirst), ("testSecond", testSecond)]
}

actor Counter {
	var n = 0
	func bump() -> Int { n += 1; return n }
}

final class AsyncTests: XCTestCase {
	func testAsync() async throws {
		try await Task.sleep(nanoseconds: 10_000_000)
		let c = Counter()
		let total = await withTaskGroup(of: Int.self) { g in
			for _ in 0..<8 { g.addTask { await c.bump() } }
			return await g.reduce(0) { max($0, $1) }
		}
		XCTAssertEqual(total, 8)
	}
	static let allTests = [("testAsync", asyncTest(testAsync))]
}

final class ExpectationTests: XCTestCase {
	func testWait() {
		let e = expectation(description: "fulfilled on another queue")
		DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(50)) { e.fulfill() }
		wait(for: [e], timeout: 10)
	}
	static let allTests = [("testWait", testWait)]
}

XCTMain([
	testCase(PassTests.allTests), testCase(FailTests.allTests), testCase(SetUpTests.allTests),
	testCase(AsyncTests.allTests), testCase(ExpectationTests.allTests),
])
