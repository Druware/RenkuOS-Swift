/*!
 * @file bench_prim.c
 * @brief OS primitive costs under libdispatch, without libdispatch, best of 5 runs in
 *        nanoseconds per operation. Usage: bench_prim [benchmark...] (default: all).
 *        Thread-local access is timed through libtls_emu.so (-femulated-tls) and, when built
 *        with HAVE_TLS_NATIVE, libtls_native.so (TLSDESC); each access is one call into the
 *        library, so compare with the tls_call_baseline (the same call without TLS).
 */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdatomic.h>
#include <unistd.h>
#if !defined(__APPLE__)
#include <semaphore.h>
#endif
#if defined(__HAIKU__)
#include <OS.h>
#include <gnu/pthread.h>
#endif
#include "bench_common.h"

/*! @brief With $PIN=<cpu> (Haiku), every ping-pong thread runs on that one CPU, which takes
 *         inter-processor wake-ups out of the round trip. */
static void
maybe_pin(void)
{
#if defined(__HAIKU__)
	const char *s = getenv("PIN");
	if (!s) return;
	cpuset_t set;
	CPU_ZERO(&set);
	CPU_SET(atoi(s), &set);
	if (pthread_setaffinity_np(pthread_self(), sizeof set, &set) != 0) {
		perror("pthread_setaffinity_np");
		exit(1);
	}
#endif
}

#if defined(__HAIKU__)
int *tls_emu_addr(void);
int *tls_emu_global_addr(void);
#if defined(HAVE_TLS_NATIVE)
int *tls_native_addr(void);
#endif

static uint64_t
b_tls_call_baseline(long n)
{
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) (*(volatile int *)tls_emu_global_addr())++;
	return now_ns() - t0;
}

static uint64_t
b_tls_emu(long n)
{
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) (*(volatile int *)tls_emu_addr())++;
	return now_ns() - t0;
}

#if defined(HAVE_TLS_NATIVE)
static uint64_t
b_tls_native(long n)
{
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) (*(volatile int *)tls_native_addr())++;
	return now_ns() - t0;
}
#endif
#endif

static pthread_key_t key;

static uint64_t
b_pthread_getspecific(long n)
{
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		void *volatile v = pthread_getspecific(key);
		(void)v;
	}
	return now_ns() - t0;
}

static uint64_t
b_sched_yield(long n)
{
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) sched_yield();
	return now_ns() - t0;
}

static uint64_t
b_clock_gettime(long n)
{
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) (void)now_ns();
	return now_ns() - t0;
}

/* ---- two-thread ping-pongs: one round trip per operation ---- */

static long pp_n;

#if !defined(__APPLE__)
static sem_t sem_a, sem_b;

static void *
sem_pong(void *arg)
{
	(void)arg;
	maybe_pin();
	for (long i = 0; i < pp_n; i++) {
		sem_wait(&sem_a);
		sem_post(&sem_b);
	}
	return NULL;
}

static uint64_t
b_sem_pingpong(long n)
{
	pthread_t th;
	sem_init(&sem_a, 0, 0);
	sem_init(&sem_b, 0, 0);
	pp_n = n;
	pthread_create(&th, NULL, sem_pong, NULL);
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		sem_post(&sem_a);
		sem_wait(&sem_b);
	}
	uint64_t t = now_ns() - t0;
	pthread_join(th, NULL);
	sem_destroy(&sem_a);
	sem_destroy(&sem_b);
	return t;
}

/* A sem_post() that wakes a sem_wait() blocked in the kernel: the waker's own cost
 * (sem_post_waker) and the time until the sleeper runs (sem_wake_latency). */
static _Atomic long spw_ready;
static _Atomic uint64_t spw_woke;

static void *
sem_post_sleeper(void *arg)
{
	(void)arg;
	maybe_pin();
	for (long i = 1; i <= pp_n; i++) {
		atomic_store(&spw_ready, i);
		sem_wait(&sem_a);
		atomic_store(&spw_woke, now_ns());
	}
	return NULL;
}

static uint64_t
sem_wake(long n, int latency)
{
	pthread_t th;
	uint64_t total = 0;
	sem_init(&sem_a, 0, 0);
	pp_n = n;
	atomic_store(&spw_ready, 0);
	pthread_create(&th, NULL, sem_post_sleeper, NULL);
	for (long i = 1; i <= n; i++) {
		while (atomic_load(&spw_ready) < i) {
		}
		// give the sleeper time to block in the kernel
		uint64_t t = now_ns();
		while (now_ns() - t < 30000) {
		}
		atomic_store(&spw_woke, 0);
		t = now_ns();
		sem_post(&sem_a);
		uint64_t posted = now_ns();
		uint64_t woke;
		while (!(woke = atomic_load(&spw_woke))) {
		}
		total += latency ? woke - t : posted - t;
	}
	pthread_join(th, NULL);
	sem_destroy(&sem_a);
	return total;
}

static uint64_t b_sem_post_waker(long n) { return sem_wake(n, 0); }
static uint64_t b_sem_wake_latency(long n) { return sem_wake(n, 1); }

/*! @brief sem_post() with nobody waiting, then sem_wait() that does not block. */
static uint64_t
b_sem_uncontended(long n)
{
	sem_init(&sem_a, 0, 0);
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		sem_post(&sem_a);
		sem_wait(&sem_a);
	}
	uint64_t t = now_ns() - t0;
	sem_destroy(&sem_a);
	return t;
}
#endif

static pthread_mutex_t mx = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cv = PTHREAD_COND_INITIALIZER;
static long turn;

static void *
cond_pong(void *arg)
{
	(void)arg;
	maybe_pin();
	pthread_mutex_lock(&mx);
	for (long i = 0; i < pp_n; i++) {
		while (turn != 2 * i + 1) pthread_cond_wait(&cv, &mx);
		turn++;
		pthread_cond_broadcast(&cv);
	}
	pthread_mutex_unlock(&mx);
	return NULL;
}

static uint64_t
b_cond_pingpong(long n)
{
	pthread_t th;
	pp_n = n;
	turn = 0;
	pthread_create(&th, NULL, cond_pong, NULL);
	uint64_t t0 = now_ns();
	pthread_mutex_lock(&mx);
	for (long i = 0; i < n; i++) {
		turn++;
		pthread_cond_broadcast(&cv);
		while (turn != 2 * i + 2) pthread_cond_wait(&cv, &mx);
	}
	pthread_mutex_unlock(&mx);
	uint64_t t = now_ns() - t0;
	pthread_join(th, NULL);
	return t;
}

static uint64_t
b_mutex_uncontended(long n)
{
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		pthread_mutex_lock(&mx);
		pthread_mutex_unlock(&mx);
	}
	return now_ns() - t0;
}

/*! @brief The pipe wake-up libdispatch's Haiku event loop uses: poll a pipe, write a byte. */
static int pa[2], pb[2];

static void
wait_readable(int fd)
{
	struct pollfd p = { .fd = fd, .events = POLLIN };
#if defined(__APPLE__)
	while (poll(&p, 1, -1) < 0 && errno == EINTR) {
	}
#else
	while (ppoll(&p, 1, NULL, NULL) < 0 && errno == EINTR) {
	}
#endif
	char c;
	(void)read(fd, &c, 1);
}

static void *
pipe_pong(void *arg)
{
	(void)arg;
	maybe_pin();
	for (long i = 0; i < pp_n; i++) {
		wait_readable(pa[0]);
		(void)write(pb[1], "x", 1);
	}
	return NULL;
}

static uint64_t
b_ppoll_pipe_pingpong(long n)
{
	pthread_t th;
	pp_n = n;
	if (pipe(pa) || pipe(pb)) { perror("pipe"); exit(1); }
	pthread_create(&th, NULL, pipe_pong, NULL);
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		(void)write(pa[1], "x", 1);
		wait_readable(pb[0]);
	}
	uint64_t t = now_ns() - t0;
	pthread_join(th, NULL);
	close(pa[0]); close(pa[1]); close(pb[0]); close(pb[1]);
	return t;
}

static uint64_t
b_malloc_free(long n)
{
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		void *volatile p = malloc(64);
		free(p);
	}
	return now_ns() - t0;
}

/*! @brief One thread mallocs 64-byte blocks, another frees them: libdispatch's pattern when a
 *         producer outruns its continuation cache (async to a queue drained elsewhere). */
#define RING 1024
static void *_Atomic ring[RING];

static void *
free_thread(void *arg)
{
	(void)arg;
	for (long i = 0; i < pp_n; i++) {
		void *p;
		while (!(p = atomic_exchange(&ring[i % RING], NULL))) {
		}
		free(p);
	}
	return NULL;
}

static uint64_t
b_malloc_xthread(long n)
{
	pthread_t th;
	pp_n = n;
	pthread_create(&th, NULL, free_thread, NULL);
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		void *p = malloc(64);
		while (atomic_load(&ring[i % RING])) {
		}
		atomic_store(&ring[i % RING], p);
	}
	pthread_join(th, NULL);
	return now_ns() - t0;
}

static uint64_t
b_thread_create_join(long n)
{
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		pthread_t th;
		pthread_create(&th, NULL, (void *(*)(void *))sched_yield, NULL);
		pthread_join(th, NULL);
	}
	return now_ns() - t0;
}

#if defined(__HAIKU__)
static uint64_t
b_find_thread(long n)
{
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		volatile thread_id t = find_thread(NULL);
		(void)t;
	}
	return now_ns() - t0;
}

static uint64_t
b_get_thread_info(long n)
{
	thread_id self = find_thread(NULL);
	thread_info info;
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) get_thread_info(self, &info);
	return now_ns() - t0;
}

static sem_id ksem_a, ksem_b;

static void *
ksem_pong(void *arg)
{
	(void)arg;
	maybe_pin();
	for (long i = 0; i < pp_n; i++) {
		acquire_sem(ksem_a);
		release_sem(ksem_b);
	}
	return NULL;
}

/*! @brief Haiku kernel semaphores, for comparison with the POSIX ones libdispatch uses. */
static uint64_t
b_kernel_sem_pingpong(long n)
{
	pthread_t th;
	ksem_a = create_sem(0, "a");
	ksem_b = create_sem(0, "b");
	pp_n = n;
	pthread_create(&th, NULL, ksem_pong, NULL);
	uint64_t t0 = now_ns();
	for (long i = 0; i < n; i++) {
		release_sem(ksem_a);
		acquire_sem(ksem_b);
	}
	uint64_t t = now_ns() - t0;
	pthread_join(th, NULL);
	delete_sem(ksem_a);
	delete_sem(ksem_b);
	return t;
}
#endif

int
main(int argc, char **argv)
{
	start_spinners();
	maybe_pin();
	if (getenv("PIN")) printf("(pinned to CPU %s)\n", getenv("PIN"));
	pthread_key_create(&key, NULL);
	pthread_setspecific(key, &key);
#define B(name, n) if (selected(argc, argv, #name)) bench(#name, b_##name, n)
#if defined(__HAIKU__)
	B(tls_call_baseline, 10000000);
	B(tls_emu, 10000000);
#if defined(HAVE_TLS_NATIVE)
	B(tls_native, 10000000);
#endif
#endif
	B(pthread_getspecific, 10000000);
	B(clock_gettime, 1000000);
	B(sched_yield, 200000);
	B(mutex_uncontended, 10000000);
#if !defined(__APPLE__)
	B(sem_uncontended, 1000000);
	B(sem_pingpong, 20000);
	B(sem_post_waker, 5000);
	B(sem_wake_latency, 5000);
#endif
	B(cond_pingpong, 20000);
	B(ppoll_pipe_pingpong, 20000);
	B(malloc_free, 1000000);
	B(malloc_xthread, 200000);
	B(thread_create_join, 2000);
#if defined(__HAIKU__)
	B(find_thread, 10000000);
	B(get_thread_info, 200000);
	B(kernel_sem_pingpong, 20000);
#endif
#undef B
	return 0;
}
