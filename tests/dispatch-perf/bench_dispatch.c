/*!
 * @file bench_dispatch.c
 * @brief libdispatch microbenchmarks (build with -fblocks), each printed as the best of 5 runs
 *        in nanoseconds per operation. Usage: bench_dispatch [benchmark...] (default: all).
 *        group_notify_dm runs the dispatch_group test's loop from dispatch_main(), as the test
 *        does; it is only run when named.
 */
#include <dispatch/dispatch.h>
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <unistd.h>
#include "bench_common.h"

static void noop(void *ctx) { (void)ctx; }

/* ---- the dispatch_group test's pattern (tests/dispatch_group.c, test_group_notify) ---- */

/*! @brief One iteration of test_group_notify2(), copied from the upstream test. */
static void
group_notify_iteration(long cycle, dispatch_group_t tested)
{
	static dispatch_queue_t rq, nq;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		rq = dispatch_queue_create("release", 0);
		dispatch_suspend(rq);
		nq = dispatch_queue_create("notify", 0);
	});
	dispatch_resume(rq);
	const int n = 1 + (int)(random() % 8);
	dispatch_group_t group = dispatch_group_create();
	dispatch_queue_t qa[n];
	dispatch_group_enter(group);
	for (int i = 0; i < n; i++) {
		char buf[48];
		snprintf(buf, sizeof buf, "T%ld-%d", cycle, i);
		qa[i] = dispatch_queue_create(buf, 0);
	}
	__block float eh = 0;
	for (int i = 0; i < n; i++) {
		dispatch_group_async(group, qa[i], ^{ eh = (float)sin(M_1_PI / cycle); });
	}
	dispatch_group_leave(group);
	dispatch_group_notify(group, nq, ^{ dispatch_group_leave(tested); });
	dispatch_sync(rq, ^{});
	dispatch_suspend(rq);
	for (int i = 0; i < n; i++) {
		dispatch_queue_t q = qa[i];
		dispatch_async(rq, ^{ dispatch_release(q); });
	}
	dispatch_release(group);
}

static long cycle_base = 1;

static uint64_t
b_group_notify(long n)
{
	dispatch_group_t tested = dispatch_group_create();
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		dispatch_group_enter(tested);
		group_notify_iteration(cycle_base++, tested);
		if (dispatch_group_wait(tested, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC))) {
			fprintf(stderr, "group_notify: timed out\n");
			exit(1);
		}
	}
	uint64_t t = now_ns() - t0;
	dispatch_release(tested);
	return t;
}

/* ---- async throughput and round trip ---- */

static uint64_t
b_async_serial(long n)
{
	dispatch_queue_t q = dispatch_queue_create("serial", NULL);
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) dispatch_async_f(q, NULL, noop);
	dispatch_sync_f(q, NULL, noop);
	uint64_t t = now_ns() - t0;
	dispatch_release(q);
	return t;
}

static uint64_t
b_async_concurrent(long n)
{
	dispatch_queue_t q = dispatch_queue_create("concurrent", DISPATCH_QUEUE_CONCURRENT);
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) dispatch_async_f(q, NULL, noop);
	dispatch_barrier_sync_f(q, NULL, noop);
	uint64_t t = now_ns() - t0;
	dispatch_release(q);
	return t;
}

static void signal_sema(void *ctx) { dispatch_semaphore_signal((dispatch_semaphore_t)ctx); }

/*! @brief One async to an idle serial queue and back: a worker wake-up plus a semaphore wake. */
static uint64_t
b_async_roundtrip(long n)
{
	dispatch_queue_t q = dispatch_queue_create("rt", NULL);
	dispatch_semaphore_t s = dispatch_semaphore_create(0);
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		dispatch_async_f(q, s, signal_sema);
		dispatch_semaphore_wait(s, DISPATCH_TIME_FOREVER);
	}
	uint64_t t = now_ns() - t0;
	dispatch_release(s);
	dispatch_release(q);
	return t;
}

/* ---- dispatch_sync with contention ---- */

#define SYNC_THREADS 4
static dispatch_queue_t sync_q;
static long sync_per_thread;

static void *
sync_thread(void *arg)
{
	(void)arg;
	for (long i = 0; i < sync_per_thread; i++) dispatch_sync_f(sync_q, NULL, noop);
	return NULL;
}

static uint64_t
b_sync_contended(long n)
{
	pthread_t th[SYNC_THREADS];
	sync_q = dispatch_queue_create("sync", NULL);
	sync_per_thread = n / SYNC_THREADS;
	uint64_t t0 = now_ns();
	for (int i = 0; i < SYNC_THREADS; i++) pthread_create(&th[i], NULL, sync_thread, NULL);
	for (int i = 0; i < SYNC_THREADS; i++) pthread_join(th[i], NULL);
	uint64_t t = now_ns() - t0;
	dispatch_release(sync_q);
	return t;
}

/* ---- dispatch_semaphore ping-pong ---- */

static dispatch_semaphore_t ping, pong;
static long pp_n;

static void *
pong_thread(void *arg)
{
	(void)arg;
	for (long i = 0; i < pp_n; i++) {
		dispatch_semaphore_wait(ping, DISPATCH_TIME_FOREVER);
		dispatch_semaphore_signal(pong);
	}
	return NULL;
}

static uint64_t
b_sema_pingpong(long n)
{
	pthread_t th;
	ping = dispatch_semaphore_create(0);
	pong = dispatch_semaphore_create(0);
	pp_n = n;
	pthread_create(&th, NULL, pong_thread, NULL);
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		dispatch_semaphore_signal(ping);
		dispatch_semaphore_wait(pong, DISPATCH_TIME_FOREVER);
	}
	uint64_t t = now_ns() - t0;
	pthread_join(th, NULL);
	dispatch_release(ping);
	dispatch_release(pong);
	return t;
}

/* ---- dispatch_once with contention ---- */

#define ONCE_THREADS 4
#define ONCE_ROUNDS_MAX 1000
#define ONCE_INIT_NS 50000
static dispatch_once_t once_preds[ONCE_ROUNDS_MAX];
static uint64_t once_done[ONCE_ROUNDS_MAX];
static _Atomic uint64_t once_ret[ONCE_ROUNDS_MAX];
static _Atomic long once_barrier;
static _Atomic uint64_t once_cpu;
static long once_rounds;

static void
once_init(void *ctx)
{
	long r = (long)ctx;
	uint64_t t0 = now_ns();
	while (now_ns() - t0 < ONCE_INIT_NS) {
	}
	once_done[r] = now_ns();
}

static uint64_t
thread_cpu_ns(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts);
	return (uint64_t)ts.tv_sec * 1000000000u + (uint64_t)ts.tv_nsec;
}

static void *
once_thread(void *arg)
{
	(void)arg;
	for (long r = 0; r < once_rounds; r++) {
		// all threads arrive, then race for once_preds[r]
		atomic_fetch_add(&once_barrier, 1);
		while (atomic_load(&once_barrier) < (r + 1) * ONCE_THREADS) {
		}
		uint64_t c0 = thread_cpu_ns();
		dispatch_once_f(&once_preds[r], (void *)r, once_init);
		uint64_t t = now_ns();
		atomic_fetch_add(&once_cpu, thread_cpu_ns() - c0);
		uint64_t prev = atomic_load(&once_ret[r]);
		while (t > prev && !atomic_compare_exchange_weak(&once_ret[r], &prev, t)) {
		}
	}
	return NULL;
}

/*! @brief Time from the initializer finishing to the last waiter returning, per round. */
static uint64_t
b_once_contended(long n)
{
	pthread_t th[ONCE_THREADS];
	once_rounds = n > ONCE_ROUNDS_MAX ? ONCE_ROUNDS_MAX : n;
	memset(once_preds, 0, sizeof once_preds);
	for (long r = 0; r < once_rounds; r++) atomic_store(&once_ret[r], 0);
	atomic_store(&once_barrier, 0);
	atomic_store(&once_cpu, 0);
	for (int i = 0; i < ONCE_THREADS; i++) pthread_create(&th[i], NULL, once_thread, NULL);
	for (int i = 0; i < ONCE_THREADS; i++) pthread_join(th[i], NULL);
	uint64_t t = 0;
	for (long r = 0; r < once_rounds; r++) t += atomic_load(&once_ret[r]) - once_done[r];
	// CPU the threads burnt inside dispatch_once beyond the initializer itself
	fprintf(stderr, "once_contended: %.1f us CPU per round in dispatch_once (initializer %d us)\n",
			(double)atomic_load(&once_cpu) / (double)once_rounds / 1e3, ONCE_INIT_NS / 1000);
	return t * (uint64_t)n / (uint64_t)once_rounds;
}

/* ---- dispatch_group_wait latency ---- */

static dispatch_group_t gw_group;
static _Atomic long gw_go;
static _Atomic uint64_t gw_t0;
static long gw_n;

static void *
gw_leaver(void *arg)
{
	(void)arg;
	for (long i = 1; i <= gw_n; i++) {
		while (atomic_load(&gw_go) < i) {
		}
		// give the waiter time to block
		uint64_t t = now_ns();
		while (now_ns() - t < 20000) {
		}
		atomic_store(&gw_t0, now_ns());
		dispatch_group_leave(gw_group);
	}
	return NULL;
}

/*! @brief From dispatch_group_leave() on one thread to dispatch_group_wait() returning. */
static uint64_t
b_group_wait(long n)
{
	pthread_t th;
	uint64_t total = 0;
	gw_group = dispatch_group_create();
	gw_n = n;
	atomic_store(&gw_go, 0);
	pthread_create(&th, NULL, gw_leaver, NULL);
	for (long i = 1; i <= n; i++) {
		dispatch_group_enter(gw_group);
		atomic_store(&gw_go, i);
		dispatch_group_wait(gw_group, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC));
		total += now_ns() - atomic_load(&gw_t0);
	}
	pthread_join(th, NULL);
	dispatch_release(gw_group);
	return total;
}

/* ---- driver ---- */

/*! Present only in a libdispatch built with -DDISPATCH_PERF_COUNTERS=1 (perf_counters.h). */
extern void _dispatch_perf_counters_get(uint64_t *out, int n) __attribute__((weak));
static const char *const counter_names[] = {
	"sem_post", "sem_wait", "sem_timedwait", "sem_wait_us", "sched_yield", "wait_on_addr",
	"wake_by_addr", "poke_slow", "thread_create", "contended_wait", "contention_usleep",
	"workq_monitor", "workq_mon_poke", "event_drain", "event_poke", "emutls", "heap_alloc", "heap_free",
};
#define NCOUNTERS ((int)(sizeof counter_names / sizeof counter_names[0]))

/*! @brief bench(), plus libdispatch's event counts per operation when it has counters. */
static void
bench_counted(const char *name, uint64_t (*fn)(long), long n)
{
	uint64_t c0[NCOUNTERS], c1[NCOUNTERS];
	if (_dispatch_perf_counters_get) _dispatch_perf_counters_get(c0, NCOUNTERS);
	bench(name, fn, n);
	if (!_dispatch_perf_counters_get) return;
	_dispatch_perf_counters_get(c1, NCOUNTERS);
	printf("  per op:");
	for (int i = 0; i < NCOUNTERS; i++) {
		double v = (double)(c1[i] - c0[i]) / (double)(n * BENCH_RUNS);
		if (i == 3) v /= 1000; // ns -> us
		if (v >= 0.005) printf(" %s=%.2f", counter_names[i], v);
	}
	printf("\n");
	fflush(stdout);
}

static int g_argc;
static char **g_argv;

static void
run_all(void)
{
#define B(name, n) if (selected(g_argc, g_argv, #name)) bench_counted(#name, b_##name, n)
	B(group_notify, 1000);
	B(async_serial, 20000);
	B(async_concurrent, 20000);
	B(async_roundtrip, 5000);
	B(sync_contended, 20000);
	B(sema_pingpong, 5000);
	B(once_contended, 200);
	B(group_wait, 1000);
#undef B
}

static void
run_dm(void *ctx)
{
	(void)ctx;
	bench_counted("group_notify_dm", b_group_notify, 1000);
	exit(0);
}

int
main(int argc, char **argv)
{
	g_argc = argc;
	g_argv = argv;
	srandom(1);
	start_spinners();
	if (argc == 2 && strcmp(argv[1], "group_notify_dm") == 0) {
		dispatch_async_f(dispatch_get_main_queue(), NULL, run_dm);
		dispatch_main();
	}
	run_all();
	return 0;
}
