// A C++ class imported as a Swift class through SWIFT_SHARED_REFERENCE (Shape.h): Swift's
// references retain and release it, and the last release deletes it.
import CxxShape

/// Holds two Swift references to one Shape (one object alive) and returns its area; both are
/// released on return, which deletes it.
func use() -> CInt {
	let a = Shape.create(3, 4)!
	let b = a
	print("live inside: \(liveShapes)")
	return b.area()
}

print("area: \(use())")
print("live after: \(liveShapes)")
