#pragma once
// The C++ library of the mixed project: header-only value types and functions, and declarations
// of what Mixed.cpp defines. Swift sees it as the clang module MixedCxx (mixed.modulemap, reached
// through the project's VFS overlay). Needs -std=c++2b for <expected>.
#include <cstdlib>
#include <expected>
#include <optional>
#include <string>
#include <swift/bridging>
#include <vector>

using IntVector = std::vector<int>;
using IntOrError = std::expected<int, std::string>;

/// A plain value type with a method.
struct Point {
	int x, y;
	int manhattan() const { return std::abs(x) + std::abs(y); }
};

/// Returns "hello, " followed by name.
inline std::string greet(const std::string &name) { return "hello, " + name; }

/// Returns 0, 1, ..., n - 1.
inline IntVector upTo(int n) {
	IntVector r;
	for (int i = 0; i < n; ++i)
		r.push_back(i);
	return r;
}

/// Returns the value of a decimal digit, nothing for any other character.
inline std::optional<int> digitValue(char c) {
	if (c < '0' || c > '9')
		return std::nullopt;
	return c - '0';
}

/// Returns x / 2 for even x, the error "odd" otherwise.
inline IntOrError checkedHalf(int x) {
	if (x % 2)
		return std::unexpected(std::string("odd"));
	return x / 2;
}

/// The error of e by value: Swift does not import expected::error(), which returns a reference.
inline std::string errorOf(const IntOrError &e) { return e.error(); }

/// An intrusively counted object (Mixed.cpp), imported as a Swift class through
/// SWIFT_SHARED_REFERENCE: Swift retains and releases it, and the last release deletes it.
class Tally {
public:
	static Tally *create() SWIFT_RETURNS_RETAINED;
	/// Adds n and returns the new total.
	int add(int n);
	/// Number of Tally objects alive.
	static int live();

private:
	Tally();
	~Tally();
	int total = 0, refCount = 1;
	friend void retainTally(Tally *);
	friend void releaseTally(Tally *);
} SWIFT_SHARED_REFERENCE(retainTally, releaseTally);

void retainTally(Tally *);
void releaseTally(Tally *);

/// Increments and returns this thread's counter (a thread_local in Mixed.cpp).
int bumpThreadLocal();
/// Calls bumpThreadLocal once on a new std::thread and returns its result.
int bumpOnNewThread();
/// Runs one increment through std::call_once on each of n std::threads and on this one, and
/// returns how often it ran in total.
int callOnceFromThreads(int n);
