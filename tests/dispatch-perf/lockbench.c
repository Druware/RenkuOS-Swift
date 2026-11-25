/*!
 * @file lockbench.c
 * @brief Whether libroot's heap mutexes spin long enough: two threads take turns at a short
 *        critical section (a few cache lines touched, like a malloc/free) under copies of
 *        libroot's __mutex_lock() with different spin policies, on the real user_mutex syscalls.
 *        Prints the best and worst of 5 runs in ns per critical section, and how many lock calls
 *        went to the kernel: spinning that is long enough avoids the kernel sleeps and the
 *        hand-off convoy (the kernel hands an unlocked mutex to a sleeping waiter, which keeps it
 *        LOCKED until that thread has woken up).
 *
 * Policies: orig (libroot before MUTEX_FLAG_ADAPTIVE: one retry), cas<N> (N test-and-set attempts
 * while LOCKED without WAITING), us<N> (spin up to N microseconds while LOCKED without WAITING;
 * libroot's adaptive heap mutexes spin 50), libroot (the running system's own __mutex_lock() on a
 * mutex created with flag 0x2, MUTEX_FLAG_ADAPTIVE; its kernel calls are not counted).
 * Built by build.sh into build/dispatch-perf/<name>/bin; run on the VM with
 * run-vm.sh <name> lockbench <policy> [iterations, default 200000] [threads, default 2].
 * More threads than CPUs gets lock holders preempted, which a spinning waiter cannot tell apart
 * from a running holder.
 */
#include <OS.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define LOCKED 0x01
#define WAITING 0x02
#define DISABLED 0x04

status_t _kern_mutex_lock(int32 *mutex, const char *name, uint32 flags, bigtime_t timeout);
status_t _kern_mutex_unblock(int32 *mutex, uint32 flags);

typedef struct { const char *name; int32 lock; uint32 flags; } lr_mutex;
void __mutex_init_etc(lr_mutex *lock, const char *name, uint32 flags);
status_t __mutex_lock(lr_mutex *lock);
void __mutex_unlock(lr_mutex *lock);

static int32 lk;
static lr_mutex lrlk;
static int mode, param; // mode 0 orig, 1 cas, 2 us, 3 libroot
#define MAX_THREADS 64
static long kernel_calls[MAX_THREADS];
static volatile long data[64];
static long iters;

static void
lock(int me)
{
	if (mode == 3) { __mutex_lock(&lrlk); return; }
	int32 old;
	if (mode == 0) {
		uint32 count = 0;
		do {
			old = atomic_test_and_set(&lk, LOCKED, 0);
			if (old == 0) return;
		} while (count++ < 1 && (old & WAITING) != 0);
	} else if (mode == 1) {
		uint32 count = 0;
		do {
			old = atomic_test_and_set(&lk, LOCKED, 0);
			if (old == 0) return;
			__asm__ volatile("yield");
		} while (count++ < (uint32)param && old == LOCKED);
	} else {
		bigtime_t end = 0;
		for (;;) {
			old = atomic_test_and_set(&lk, LOCKED, 0);
			if (old == 0) return;
			if (old != LOCKED) break;
			bigtime_t now = system_time();
			if (end == 0) end = now + param;
			else if (now > end) break;
			__asm__ volatile("yield");
		}
	}
	kernel_calls[me]++;
	while (_kern_mutex_lock(&lk, "lockbench", 0, 0) == B_INTERRUPTED) {
	}
}

static void
unlock(void)
{
	if (mode == 3) { __mutex_unlock(&lrlk); return; }
	int32 old = atomic_and(&lk, ~(int32)LOCKED);
	if ((old & WAITING) != 0) _kern_mutex_unblock(&lk, 0);
}

static void *
worker(void *arg)
{
	int me = (int)(long)arg;
	for (long i = 0; i < iters; i++) {
		lock(me);
		for (int j = 0; j < 64; j += 8) data[j]++; // a few cache lines, like heap metadata
		unlock();
		for (volatile int k = 0; k < 20; k++) {
		}
	}
	return NULL;
}

int
main(int argc, char **argv)
{
	iters = argc > 2 ? atol(argv[2]) : 200000;
	const char *m = argc > 1 ? argv[1] : "orig";
	if (!strcmp(m, "orig")) mode = 0;
	else if (!strncmp(m, "cas", 3)) { mode = 1; param = atoi(m + 3); }
	else if (!strncmp(m, "us", 2)) { mode = 2; param = atoi(m + 2); }
	else if (!strcmp(m, "libroot")) { mode = 3; __mutex_init_etc(&lrlk, "lockbench", 0x2); }
	else { fprintf(stderr, "usage: lockbench orig|cas<N>|us<N>|libroot [iterations] [threads]\n"); return 1; }
	int threads = argc > 3 ? atoi(argv[3]) : 2;
	if (threads < 1 || threads > MAX_THREADS) { fprintf(stderr, "threads: 1 to %d\n", MAX_THREADS); return 1; }
	double best = 1e300, worst = 0;
	long kc = 0;
	for (int r = 0; r < 5; r++) {
		pthread_t th[MAX_THREADS];
		memset(kernel_calls, 0, sizeof(kernel_calls));
		bigtime_t t0 = system_time();
		for (int i = 0; i < threads; i++) pthread_create(&th[i], NULL, worker, (void *)(long)i);
		for (int i = 0; i < threads; i++) pthread_join(th[i], NULL);
		double per = (double)(system_time() - t0) * 1000.0 / ((double)threads * iters);
		if (per < best) best = per;
		if (per > worst) worst = per;
		for (int i = 0; i < threads; i++) kc += kernel_calls[i];
	}
	printf("lockbench %-8s %d threads %10.1f ns/section (worst %.1f), kernel lock calls %.2f%%%s\n",
		m, threads, best, worst, 100.0 * kc / (5.0 * threads * iters),
		mode == 3 ? " (not counted)" : "");
	return 0;
}
