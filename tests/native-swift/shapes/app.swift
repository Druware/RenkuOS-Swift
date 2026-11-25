// Uses the Shapes module from mods/ (built by the first swiftc of cases.sh modules).
import Shapes
import Glibc

let shapes: [any Shape] = [Square(side: 3), Rectangle(width: 2, height: 5)]
let squares = (1...4).map { Square(side: Double($0)) }
let total = shapes.reduce(0) { $0 + $1.area } + totalArea(squares)
print("total area: \(total)")
guard total == 49 else { print("FAIL"); exit(1) }
print("PASS")
