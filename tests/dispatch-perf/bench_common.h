/*!
 * @file bench_common.h
 * @brief Timing helpers shared by the dispatch-perf benchmarks: a monotonic clock and a
 *        best-of-5 driver that prints one line per benchmark.
 */
#ifndef BENCH_COMMON_H
#define BENCH_COMMON_H

#include <pthread.h>
#if defined(__HAIKU__)
#include <OS.h>
#endif
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <sys/resource.h>

#define BENCH_RUNS 5

static inline uint64_t
now_ns(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint64_t)ts.tv_sec * 1000000000u + (uint64_t)ts.tv_nsec;
}

static inline uint64_t
process_cpu_ns(void)
{
	struct rusage ru;
	getrusage(RUSAGE_SELF, &ru);
	return ((uint64_t)ru.ru_utime.tv_sec + (uint64_t)ru.ru_stime.tv_sec) * 1000000000u +
			((uint64_t)ru.ru_utime.tv_usec + (uint64_t)ru.ru_stime.tv_usec) * 1000u;
}

/*!
 * @brief Runs @p fn BENCH_RUNS times and prints the best and worst time per operation.
 * @param fn returns the total nanoseconds its @p n operations took (it may time only part of
 *        its work, e.g. a latency).
 */
static inline void
bench(const char *name, uint64_t (*fn)(long), long n)
{
	double best = 1e300, worst = 0;
	uint64_t cpu0 = process_cpu_ns();
	for (int r = 0; r < BENCH_RUNS; r++) {
		double per = (double)fn(n) / (double)n;
		if (per < best) best = per;
		if (per > worst) worst = per;
	}
	// CPU time of all threads, averaged over the runs: what spinning costs
	double cpu = (double)(process_cpu_ns() - cpu0) / (double)(n * BENCH_RUNS);
	printf("%-24s %12.1f ns/op  (worst %.1f, cpu %.1f ns/op, n=%ld)\n", name, best, worst,
			cpu, n);
	fflush(stdout);
}

static void *
spin_forever(void *arg)
{
	(void)arg;
#if defined(__HAIKU__)
	// $SPINPRIO=1 makes the spinners B_LOWEST_ACTIVE_PRIORITY: any real thread preempts them,
	// so they only keep idle CPUs from halting (a user-space stand-in for idle polling)
	const char *p = getenv("SPINPRIO");
	if (p) set_thread_priority(find_thread(NULL), atoi(p));
#endif
	for (;;) {
		__asm__ volatile("" ::: "memory");
	}
	return NULL;
}

/*!
 * @brief Starts $SPIN busy-looping threads, which keep that many CPUs out of their idle
 *        state, to tell wake-up latency of idle CPUs apart from the rest.
 */
static inline void
start_spinners(void)
{
	const char *s = getenv("SPIN");
	int k = s ? atoi(s) : 0;
	for (int i = 0; i < k; i++) {
		pthread_t th;
		pthread_create(&th, NULL, spin_forever, NULL);
	}
	if (k) printf("(%d spinning threads)\n", k);
}

/*! @brief True if argv[1..] is empty or names @p name, so a run can select benchmarks. */
static inline int
selected(int argc, char **argv, const char *name)
{
	if (argc < 2) return 1;
	for (int i = 1; i < argc; i++) {
		if (strcmp(argv[i], name) == 0) return 1;
	}
	return 0;
}

#endif
