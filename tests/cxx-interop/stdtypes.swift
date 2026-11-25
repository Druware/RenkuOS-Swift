// std::string and std::vector both ways through CxxStdlib (Std.h).
import CxxStd
import CxxStdlib

let shouted = String(shout(std.string("hello, haiku")))
print("string: \(shouted) \(shouted.utf8.count)")
let v = IntVector([1, 2, 3, 4])
let sq = squares(v)
print("vector: \(Array(sq)) size \(sq.size())")
print("sum: \(sq.reduce(0, +))")
