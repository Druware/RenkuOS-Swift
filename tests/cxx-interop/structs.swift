// A C++ struct with a constructor and methods (Types.h), used as a Swift value type.
import CxxTypes

var c = Counter(5)
c.add(3)
let copy = c
c.add(1)
print("count: \(c.count)")
print("doubled: \(c.doubled())")
print("copy: \(copy.count)")
