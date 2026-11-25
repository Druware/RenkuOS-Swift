// Built by CMakeLists.txt with WEBKIT_SWIFT_CXX_INTEROP_FLAGS: CMake compiles and links a Swift
// program that uses CxxStdlib on RenkuOS.
import CxxStdlib

let s = std.string("webkit")
print("std::string size: \(s.size())")
print(s.size() == 6 ? "PASS" : "FAIL")
