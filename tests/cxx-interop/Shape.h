#pragma once
#include <swift/bridging>

/// Number of Shape objects alive, so that Swift can check it releases them.
inline int liveShapes = 0;

/// An intrusively counted C++ object, imported as a Swift class (a foreign reference type):
/// Swift retains and releases it with retainShape and releaseShape.
class Shape {
public:
	static Shape *create(int width, int height) SWIFT_RETURNS_RETAINED {
		return new Shape(width, height);
	}
	int area() const { return width * height; }
	int refs() const { return refCount; }

private:
	Shape(int w, int h) : width(w), height(h) { ++liveShapes; }
	~Shape() { --liveShapes; }
	int width, height, refCount = 1;
	friend void retainShape(Shape *);
	friend void releaseShape(Shape *);
} SWIFT_SHARED_REFERENCE(retainShape, releaseShape);

inline void retainShape(Shape *s) { ++s->refCount; }
inline void releaseShape(Shape *s) {
	if (--s->refCount == 0)
		delete s;
}
