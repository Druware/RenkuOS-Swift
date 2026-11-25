#pragma once
// Functions compiled by clang++ (exception.cpp, tls.cpp), declared here for Swift.

/// a / b; for b == 0 it throws inside, catches there, records the message and returns -1.
int checkedDivide(int a, int b);
/// The message of the last exception checkedDivide caught, or "".
const char *lastErrorMessage();

/// Increments and returns this thread's counter (a thread_local in tls.cpp).
int bumpThreadLocal();
/// Calls bumpThreadLocal once on a new std::thread and returns its result.
int bumpOnNewThread();
/// Runs a counter increment through std::call_once on each of n std::threads and on this one,
/// and returns how often it ran.
int callOnceFromThreads(int n);

/// Like bumpThreadLocal, but inline, so the Swift compiler's clang emits the thread_local.
inline int bumpInlineThreadLocal() {
	static thread_local int n = 0;
	return ++n;
}
