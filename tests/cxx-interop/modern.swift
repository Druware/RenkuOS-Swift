// std::optional and std::expected, compiled with -Xcc -std=c++2b (Modern.h). expected::value()
// returns a reference, which Swift does not import; operator* (pointee) does the same job.
import CxxModern
import CxxStdlib

print("half 8: \(Optional(fromCxx: half(8)).map(String.init) ?? "nil")")
print("half 3: \(Optional(fromCxx: half(3)).map(String.init) ?? "nil")")
let ok = tenfold(4)
print("tenfold 4: \(ok.has_value()) \(ok.pointee)")
let bad = tenfold(-1)
print("tenfold -1: \(bad.has_value()) \(String(errorOf(bad)))")
