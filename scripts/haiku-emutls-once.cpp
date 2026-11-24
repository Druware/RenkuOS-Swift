// shortcut: std::call_once (and std::future, which uses it) in libstdc++'s <mutex> stores the
// callable in the thread-locals std::__once_callable and std::__once_call, inline, then has
// pthread_once run __once_proxy from libstdc++.so, which reads them back. RenkuOS's libstdc++ has
// them as native TLS, but code built with -femulated-tls (needed while runtime_loader rejects
// R_AARCH64_TLSDESC) refers to emulated copies (__emutls_v.*) that libstdc++ lacks, so it does not
// link. This file supplies those copies and a __once_proxy that reads them. All three are hidden:
// each executable or shared library linking this object resolves its own references here, and
// libstdc++'s own call_once, which takes __once_proxy through the GOT, keeps using its native
// copies. Compile with -femulated-tls and link into every C++ executable and shared library.
// Drop with -femulated-tls, once the TLSDESC-capable loader (RenkuOS branch arm64/loader-tlsdesc)
// is deployed.
namespace std {
__attribute__((visibility("hidden"))) __thread void *__once_callable;
__attribute__((visibility("hidden"))) __thread void (*__once_call)();
} // namespace std

// As libstdc++'s src/c++11/mutex.cc does with TLS.
extern "C" __attribute__((visibility("hidden"))) void __once_proxy() { std::__once_call(); }
