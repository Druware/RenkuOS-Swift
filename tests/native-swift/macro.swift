// A stdlib macro: @DebugDescription (the SwiftMacros plugin, loaded by the compiler on RenkuOS)
// turns debugDescription into an LLDB summary record in the .lldbsummaries section. cases.sh
// checks that section; this program checks the description itself. Prints PASS and exits 0.
import Glibc

@DebugDescription
struct Point: CustomDebugStringConvertible {
	var x: Int
	var y: Int
	var debugDescription: String { "(\(x), \(y))" }
}

let text = String(reflecting: Point(x: 3, y: 4))
print(text)
guard text == "(3, 4)" else { print("FAIL"); exit(1) }
print("PASS")
