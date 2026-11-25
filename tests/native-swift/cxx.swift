// C++ interop compiled on RenkuOS: std::string and std::vector through CxxStdlib both ways, and
// joined() from cxx/Joined.h, a C++ header imported through its module map, renamed by an
// annotation from <swift/bridging>.
import CxxStdlib
import Joined

let s = std.string("renkuos")
var v = IntVector()
for x: CInt in [3, 1, 4] { v.push_back(x) }
let j = String(joined(v, separator: std.string(", ")))
print("string: \(String(s)) size \(s.size())")
print("vector: \(Array(v)) size \(v.size())")
print("joined: \(j)")
print(String(s) == "renkuos" && Array(v) == [3, 1, 4] && j == "3, 1, 4" ? "PASS" : "FAIL")
