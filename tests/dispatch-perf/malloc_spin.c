/*!
 * @file malloc_spin.c
 * @brief Experiment, not a fix: libmallocspin.so interposes malloc() and friends and runs each
 *        call under one spin lock, so libroot's heap mutexes never see contention and never
 *        put a thread to sleep. Linked before libroot, it estimates what an adaptive (spinning)
 *        or thread-caching libroot malloc would gain for libdispatch's cross-thread
 *        allocate/free pattern. Every caller in the process is serialized through it.
 */
#include <dlfcn.h>
#include <sched.h>
#include <stdatomic.h>
#include <stddef.h>

static atomic_flag lk = ATOMIC_FLAG_INIT;
static void *(*real_malloc)(size_t);
static void *(*real_calloc)(size_t, size_t);
static void *(*real_realloc)(void *, size_t);
static void (*real_free)(void *);
static int (*real_posix_memalign)(void **, size_t, size_t);

__attribute__((constructor)) static void
init(void)
{
	real_malloc = dlsym(RTLD_NEXT, "malloc");
	real_calloc = dlsym(RTLD_NEXT, "calloc");
	real_realloc = dlsym(RTLD_NEXT, "realloc");
	real_free = dlsym(RTLD_NEXT, "free");
	real_posix_memalign = dlsym(RTLD_NEXT, "posix_memalign");
}

static void
lock(void)
{
	// another library's constructor may allocate before ours has run
	if (!real_free) init();
	for (int n = 0; atomic_flag_test_and_set_explicit(&lk, memory_order_acquire); n++) {
		if (n < 1000) {
			__asm__ volatile("yield");
		} else {
			sched_yield();
			n = 0;
		}
	}
}

static void unlock(void) { atomic_flag_clear_explicit(&lk, memory_order_release); }

void *malloc(size_t s) { lock(); void *p = real_malloc(s); unlock(); return p; }
void *calloc(size_t n, size_t s) { lock(); void *p = real_calloc(n, s); unlock(); return p; }
void *realloc(void *o, size_t s) { lock(); void *p = real_realloc(o, s); unlock(); return p; }
void free(void *p) { lock(); real_free(p); unlock(); }

int
posix_memalign(void **p, size_t a, size_t s)
{
	lock();
	int r = real_posix_memalign(p, a, s);
	unlock();
	return r;
}
