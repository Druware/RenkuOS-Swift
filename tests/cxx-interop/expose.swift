// Swift functions exposed to C++ (expose-main.cpp) through the generated header; `scaled` is
// internal, so the header needs -emit-clang-header-min-access internal.
@_expose(Cxx)
public func fibonacci(_ n: Int) -> Int {
	var (a, b) = (0, 1)
	for _ in 0..<n { (a, b) = (b, a + b) }
	return a
}

@_expose(Cxx)
func scaled(_ x: Int32, by factor: Int32) -> Int32 { x * factor }
