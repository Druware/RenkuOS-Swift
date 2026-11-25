#pragma once
#include <string>
#include <vector>
using IntVector = std::vector<int>;

/// Returns the elements of v in order, separated by sep.
inline std::string joined(const IntVector &v, const std::string &sep) {
	std::string r;
	for (size_t i = 0; i < v.size(); i++)
		r += (i ? sep : "") + std::to_string(v[i]);
	return r;
}
