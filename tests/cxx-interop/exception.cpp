#include "Native.h"
#include <stdexcept>
#include <string>

static std::string lastError;

int checkedDivide(int a, int b) {
	try {
		if (b == 0)
			throw std::domain_error("division by zero");
		return a / b;
	} catch (const std::exception &e) {
		lastError = e.what();
		return -1;
	}
}

const char *lastErrorMessage() { return lastError.c_str(); }
