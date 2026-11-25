#pragma once
// C++23: compile with -Xcc -std=c++2b.
#include <expected>
#include <optional>
#include <string>
using IntOrError = std::expected<int, std::string>;

/// Returns x / 2 for even x, nothing for odd x.
inline std::optional<int> half(int x) {
	if (x % 2)
		return std::nullopt;
	return x / 2;
}

/// Returns x * 10 for x >= 0, the error "negative" otherwise.
inline IntOrError tenfold(int x) {
	if (x < 0)
		return std::unexpected(std::string("negative"));
	return x * 10;
}

/// The error of e by value: Swift does not import expected::error(), which returns a reference.
inline std::string errorOf(const IntOrError &e) { return e.error(); }
