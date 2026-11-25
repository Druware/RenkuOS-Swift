#pragma once
/// A C++ struct with a constructor and methods, imported as a Swift struct.
struct Counter {
	int count = 0;
	explicit Counter(int start) : count(start) {}
	void add(int n) { count += n; }
	int doubled() const { return count * 2; }
};

/// A class template, which Swift uses through the instantiations named below.
template <typename T> struct Pair {
	T first;
	T second;
	T sum() const { return first + second; }
	Pair swapped() const { return {second, first}; }
};
using IntPair = Pair<int>;
using DoublePair = Pair<double>;

/// A function template, instantiated by the Swift call.
template <typename T> T largest(T a, T b) { return a < b ? b : a; }
