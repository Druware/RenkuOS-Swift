/*
 * RenkuOS libdispatch stress test (heavy: run it only when the VM is otherwise idle).
 * 1. 10,000 dispatch_async calls onto a concurrent queue in a group; the counter must be 10,000.
 * 2. 100 one-shot timer sources, created in shuffled order with deadlines 5 ms apart, must fire
 *    in deadline order, none early, each within TOLERANCE_MS of its deadline.
 * Prints [PASS]/[FAIL] per check and exits non-zero on any failure.
 */
#include <dispatch/dispatch.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

#define ASYNC_COUNT 10000
#define TIMER_COUNT 100
#define SPACING_MS 5
#define TOLERANCE_MS 20

static int failures;

static void
check(const char *what, int ok)
{
	printf("[%s] %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok) failures++;
}

static int64_t
now_ns(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (int64_t)ts.tv_sec * 1000000000 + ts.tv_nsec;
}

static void
test_async(void)
{
	dispatch_queue_t q = dispatch_queue_create("stress", DISPATCH_QUEUE_CONCURRENT);
	dispatch_group_t g = dispatch_group_create();
	static atomic_int counter;
	int64_t start = now_ns();
	for (int i = 0; i < ASYNC_COUNT; i++) {
		dispatch_group_async(g, q, ^{ atomic_fetch_add(&counter, 1); });
	}
	long timed_out = dispatch_group_wait(g, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC));
	printf("%d async blocks: counter %d in %lld ms\n", ASYNC_COUNT, atomic_load(&counter),
			(long long)((now_ns() - start) / 1000000));
	check("10,000 dispatch_async onto a concurrent queue, group wait, counter",
			!timed_out && atomic_load(&counter) == ASYNC_COUNT);
	dispatch_release(g);
	dispatch_release(q);
}

static void
test_timers(void)
{
	// handlers run on one serial queue, so their order is the order the timers fired in
	dispatch_queue_t q = dispatch_queue_create("timers", NULL);
	dispatch_group_t g = dispatch_group_create();
	static int order[TIMER_COUNT];
	static int64_t late_ns[TIMER_COUNT];
	static int fired;
	dispatch_time_t base = dispatch_time(DISPATCH_TIME_NOW, 0);
	int64_t t0 = now_ns(); // CLOCK_MONOTONIC is also dispatch's uptime clock on Haiku
	const int64_t lead_ns = 200 * 1000000LL; // time to create all the timers first

	for (int k = 0; k < TIMER_COUNT; k++) {
		int i = (k * 37) % TIMER_COUNT; // 37 is coprime to 100: a permutation
		int64_t offset = lead_ns + (int64_t)i * SPACING_MS * 1000000;
		dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, q);
		dispatch_source_set_timer(t, dispatch_time(base, offset), DISPATCH_TIME_FOREVER, 0);
		dispatch_group_enter(g);
		dispatch_source_set_event_handler(t, ^{
			late_ns[i] = now_ns() - t0 - offset;
			order[fired++] = i;
			dispatch_source_cancel(t);
			dispatch_release(t);
			dispatch_group_leave(g);
		});
		dispatch_resume(t);
	}
	long timed_out = dispatch_group_wait(g, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC));
	int in_order = !timed_out && fired == TIMER_COUNT;
	int64_t worst = 0, earliest = 0;
	for (int k = 0; in_order && k < TIMER_COUNT; k++) {
		if (order[k] != k) {
			printf("position %d fired timer %d\n", k, order[k]);
			in_order = 0;
		}
	}
	for (int i = 0; i < fired; i++) {
		if (late_ns[i] > worst) worst = late_ns[i];
		if (late_ns[i] < earliest) earliest = late_ns[i];
	}
	printf("%d/%d timers fired; latest %.3f ms late, earliest %.3f ms early\n", fired, TIMER_COUNT,
			worst / 1e6, -earliest / 1e6);
	check("100 timers fired in deadline order", in_order);
	check("no timer fired early (1 ms slack)", earliest > -1000000);
	check("every timer fired within TOLERANCE_MS (20 ms) of its deadline",
			worst <= TOLERANCE_MS * 1000000LL);
	dispatch_release(g);
	dispatch_release(q);
}

int
main(void)
{
	setvbuf(stdout, NULL, _IOLBF, 0);
	test_async();
	test_timers();
	printf("%s\n", failures ? "haiku_stress: FAIL" : "haiku_stress: PASS");
	return failures ? 1 : 0;
}
