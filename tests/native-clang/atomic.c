/* Case d: <stdatomic.h> with an _Atomic pointer. GCC's own stdatomic.h rejects this under clang,
 * so this compiles only when clang's resource headers are used (not GCC's builtin headers). */
#include <stdatomic.h>
#include <stdio.h>

static int a = 1, b = 2;
static _Atomic(int *) ptr = &a;
static atomic_int count = 0;

int main(void) {
	int *expected = &a;
	if (!atomic_compare_exchange_strong(&ptr, &expected, &b) || atomic_load(&ptr) != &b) {
		printf("FAIL: compare_exchange on _Atomic(int *)\n");
		return 1;
	}
	atomic_fetch_add_explicit(&count, 41, memory_order_relaxed);
	atomic_fetch_add(&count, 1);
	if (atomic_load(&count) != 42 || *atomic_exchange(&ptr, &a) != 2) {
		printf("FAIL: atomic_int or exchange\n");
		return 1;
	}
	printf("PASS: _Atomic pointer and atomic_int\n");
	return 0;
}
