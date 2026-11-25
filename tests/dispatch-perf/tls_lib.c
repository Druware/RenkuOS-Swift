/*!
 * @file tls_lib.c
 * @brief A shared library with one thread-local variable, built once per TLS model (emulated,
 *        TLSDESC) so bench_prim can time one access as an out-of-line call. TLS_NAME names the
 *        exported functions; <TLS_NAME>_global_addr is the same call without TLS, as a baseline.
 */
#define CAT2(a, b) a##b
#define CAT(a, b) CAT2(a, b)

static __thread int tls_var;
static int global_var;

__attribute__((noinline)) int *CAT(TLS_NAME, _addr)(void) { return &tls_var; }
__attribute__((noinline)) int *CAT(TLS_NAME, _global_addr)(void) { return &global_var; }
