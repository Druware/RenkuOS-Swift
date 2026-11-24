// Case c: libstdc++ through the native clang++: iostream, exceptions, std::thread, a thread_local
// with a destructor (run at each thread's exit) and std::atomic.
#include <atomic>
#include <iostream>
#include <stdexcept>
#include <thread>
#include <vector>

static std::atomic<int> destroyed{0};
static std::atomic<long> total{0};

struct PerThread {
	int value = 0;
	~PerThread() { destroyed.fetch_add(1); }
};
static thread_local PerThread local;

int main() {
	try {
		throw std::runtime_error("thrown");
	} catch (const std::exception &e) {
		std::cout << "caught: " << e.what() << '\n';
	}

	const int threads = 4, adds = 10000;
	std::vector<std::thread> pool;
	for (int i = 0; i < threads; i++)
		pool.emplace_back([] {
			for (int j = 0; j < adds; j++) {
				local.value++;
				total.fetch_add(1, std::memory_order_relaxed);
			}
			if (local.value != adds)
				throw std::logic_error("thread_local shared between threads");
		});
	for (auto &t : pool)
		t.join();

	if (total != long(threads) * adds || destroyed != threads) {
		std::cout << "FAIL: total " << total << ", destructors " << destroyed << '\n';
		return 1;
	}
	std::cout << "PASS: " << threads << " threads, total " << total << ", " << destroyed
		  << " thread_local destructors\n";
	return 0;
}
