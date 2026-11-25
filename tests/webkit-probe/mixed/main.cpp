// The C++ executable: calls the Swift library through its generated header, as WebKit's C++
// includes WebKit-Swift-Generated.h, and uses std::call_once itself.
#include "Mixed.h"
#include "MixedSwift-Swift.h"
#include <cstdio>
#include <mutex>

int main() {
	MixedSwift::mixedReport();
	std::printf("swift public: %ld\n", static_cast<long>(MixedSwift::mixedVectorSum(10)));
	std::printf("swift internal: %d\n", MixedSwift::mixedTallyTotal(4));
	std::printf("tally live at end: %d\n", Tally::live());
	static std::once_flag once;
	int runs = 0;
	for (int i = 0; i < 3; ++i)
		std::call_once(once, [&runs] { ++runs; });
	std::printf("main call_once: %d\n", runs);
	return 0;
}
