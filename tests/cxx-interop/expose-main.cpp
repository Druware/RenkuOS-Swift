// A C++ main calling the Swift functions of expose.swift through its generated header.
#include "expose-Swift.h"
#include <cstdio>

int main() {
	std::printf("fibonacci 10: %ld\n", static_cast<long>(Expose::fibonacci(10)));
	std::printf("fibonacci 50: %ld\n", static_cast<long>(Expose::fibonacci(50)));
	std::printf("scaled: %d\n", Expose::scaled(6, 7));
	return 0;
}
