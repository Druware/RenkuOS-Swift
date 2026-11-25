// Class template instantiations through C++ type aliases, and a function template (Types.h).
import CxxTypes

var p = IntPair()
p.first = 2
p.second = 40
let s = p.swapped()
print("int pair: \(p.sum()) \(s.first) \(s.second)")
var d = DoublePair()
d.first = 1.5
d.second = 0.25
print("double pair: \(d.sum())")
print("largest: \(largest(CInt(3), CInt(7))) \(largest(2.5, -1.0))")
