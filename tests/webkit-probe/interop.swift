// C++ interop, as WebKit's Swift uses it: CxxStdlib imported (internal by default, under
// InternalImportsByDefault), and functions exposed to C++, one internal (-emit-clang-header-min-access).
import CxxStdlib

@_expose(Cxx)
public func probeLength(_ extra: Int) -> Int {
	Int(std.string("webkit").size()) + extra
}

@_expose(Cxx)
func probeInternalTwice(_ x: Int) -> Int {
	2 * x
}
