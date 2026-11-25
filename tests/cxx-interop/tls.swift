// thread_local and std::call_once in C++ (tls.cpp and an inline function of Native.h) called from
// Swift. Under emulated TLS the program links haiku-emutls-once.o (see its header).
import CxxNative

print("thread_local: \(bumpThreadLocal()) \(bumpThreadLocal()) \(bumpThreadLocal())")
print("new thread: \(bumpOnNewThread())")
print("this thread: \(bumpThreadLocal())")
print("inline thread_local: \(bumpInlineThreadLocal()) \(bumpInlineThreadLocal())")
print("call_once runs: \(callOnceFromThreads(4)) \(callOnceFromThreads(4))")
