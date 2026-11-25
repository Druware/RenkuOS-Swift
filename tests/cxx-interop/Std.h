#pragma once
#include <cctype>
#include <string>
#include <vector>
using IntVector = std::vector<int>;

/// Returns s in upper case with "!" appended.
inline std::string shout(const std::string &s) {
	std::string r = s;
	for (auto &c : r)
		c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
	return r + "!";
}

/// Returns the squares of v, in order.
inline IntVector squares(const IntVector &v) {
	IntVector r;
	for (int x : v)
		r.push_back(x * x);
	return r;
}
