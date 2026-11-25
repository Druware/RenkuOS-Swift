#include "Native.h"
#include <mutex>
#include <thread>
#include <vector>

static thread_local int perThread = 0;

int bumpThreadLocal() { return ++perThread; }

int bumpOnNewThread() {
	int r = 0;
	std::thread t([&r] { r = bumpThreadLocal(); });
	t.join();
	return r;
}

static std::once_flag once;
static int onceRuns = 0;

int callOnceFromThreads(int n) {
	auto run = [] { std::call_once(once, [] { ++onceRuns; }); };
	std::vector<std::thread> threads;
	for (int i = 0; i < n; ++i)
		threads.emplace_back(run);
	run();
	for (auto &t : threads)
		t.join();
	return onceRuns;
}
