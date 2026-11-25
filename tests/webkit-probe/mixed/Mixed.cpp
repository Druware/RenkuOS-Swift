// The non-inline part of the C++ library (Mixed.h): the shared-reference class, a thread_local
// and a std::call_once.
#include "Mixed.h"
#include <mutex>
#include <thread>

static int liveTallies = 0;

Tally *Tally::create() { return new Tally(); }
int Tally::add(int n) { return total += n; }
int Tally::live() { return liveTallies; }
Tally::Tally() { ++liveTallies; }
Tally::~Tally() { --liveTallies; }

void retainTally(Tally *t) { ++t->refCount; }
void releaseTally(Tally *t) {
	if (--t->refCount == 0)
		delete t;
}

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
