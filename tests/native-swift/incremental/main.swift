// Module Incr, file 1 of 3 (cases.sh incr): uses a.swift and b.swift.
import Glibc

let value = double(increment(20))
print("value: \(value)")
guard value == 42 else { print("FAIL"); exit(1) }
print("PASS")
