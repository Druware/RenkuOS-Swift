/*
 * RenkuOS libdispatch checks the upstream tests do not cover: dispatch_once from many threads,
 * dispatch_sync, global queues of every priority, a write source on a pipe, the worker stack size,
 * the unsupported source types failing cleanly, and dispatch_main with the main queue.
 * Prints [PASS]/[FAIL] per check and exits non-zero on any failure.
 */
#include <dispatch/dispatch.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

extern int pthread_getattr_np(pthread_t thread, pthread_attr_t *attr);

static int failures;
static int in_dispatch_main;

static void
check(const char *what, int ok)
{
	printf("[%s] %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok) failures++;
}

static void
test_once(void)
{
	static dispatch_once_t pred;
	static atomic_int calls;
	dispatch_apply(64, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^(size_t i) {
		(void)i;
		dispatch_once(&pred, ^{
			usleep(20000); // make the other threads wait in dispatch_once
			atomic_fetch_add(&calls, 1);
		});
	});
	check("dispatch_once ran its block exactly once for 64 callers", atomic_load(&calls) == 1);
}

static void
test_sync(void)
{
	dispatch_queue_t serial = dispatch_queue_create("serial", NULL);
	dispatch_queue_t concurrent = dispatch_queue_create("concurrent", DISPATCH_QUEUE_CONCURRENT);
	__block int value = 0;
	dispatch_sync(serial, ^{ value = 1; });
	dispatch_sync(concurrent, ^{ value += 1; });
	dispatch_barrier_sync(concurrent, ^{ value += 1; });
	check("dispatch_sync and dispatch_barrier_sync ran inline", value == 3);
	dispatch_release(serial);
	dispatch_release(concurrent);
}

static void
test_global_queues(void)
{
	const long classes[] = { DISPATCH_QUEUE_PRIORITY_HIGH, DISPATCH_QUEUE_PRIORITY_DEFAULT,
		DISPATCH_QUEUE_PRIORITY_LOW, DISPATCH_QUEUE_PRIORITY_BACKGROUND };
	dispatch_group_t g = dispatch_group_create();
	__block atomic_int ran = 0;
	for (size_t i = 0; i < sizeof(classes) / sizeof(classes[0]); i++) {
		dispatch_queue_t q = dispatch_get_global_queue(classes[i], 0);
		dispatch_group_async(g, q, ^{ atomic_fetch_add(&ran, 1); });
	}
	long timed_out = dispatch_group_wait(g, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
	check("a block ran on each global queue priority", !timed_out && atomic_load(&ran) == 4);
	dispatch_release(g);
}

static void
test_worker_stack(void)
{
	__block size_t size = 0;
	dispatch_semaphore_t done = dispatch_semaphore_create(0);
	// async, not sync: dispatch_sync onto a global queue runs on the calling thread
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		pthread_attr_t attr;
		if (pthread_getattr_np(pthread_self(), &attr) == 0) {
			pthread_attr_getstacksize(&attr, &size);
			pthread_attr_destroy(&attr);
		}
		dispatch_semaphore_signal(done);
	});
	dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
	dispatch_release(done);
	printf("worker stack size: %zu KiB\n", size / 1024);
	check("worker threads have at least 512 KiB of stack", size >= 512 * 1024);
}

static void
test_write_source(void)
{
	int fds[2];
	if (pipe(fds) != 0) {
		check("pipe()", 0);
		return;
	}
	int wfd = fds[1];
	dispatch_semaphore_t sema = dispatch_semaphore_create(0);
	dispatch_source_t ws = dispatch_source_create(DISPATCH_SOURCE_TYPE_WRITE, (uintptr_t)fds[1], 0,
			dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0));
	dispatch_source_set_event_handler(ws, ^{
		ssize_t n = write(wfd, "ping", 4);
		dispatch_source_cancel(ws);
		if (n == 4) dispatch_semaphore_signal(sema);
	});
	dispatch_resume(ws);
	long timed_out = dispatch_semaphore_wait(sema, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
	char buf[4] = { 0 };
	check("write source fired on an empty pipe",
			!timed_out && read(fds[0], buf, 4) == 4 && buf[0] == 'p');
	dispatch_release(ws);
	dispatch_release(sema);
	close(fds[0]);
	close(fds[1]);
}

static void
test_signal_source_unsupported(void)
{
	signal(SIGUSR1, SIG_IGN);
	__block atomic_int fired = 0;
	dispatch_semaphore_t canceled = dispatch_semaphore_create(0);
	dispatch_source_t ss = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0,
			dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0));
	check("signal source can be created", ss != NULL);
	if (!ss) return;
	dispatch_source_set_event_handler(ss, ^{ atomic_fetch_add(&fired, 1); });
	dispatch_source_set_cancel_handler(ss, ^{ dispatch_semaphore_signal(canceled); });
	dispatch_resume(ss);
	usleep(100000);
	raise(SIGUSR1);
	usleep(300000);
	dispatch_source_cancel(ss);
	long timed_out = dispatch_semaphore_wait(canceled, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
	printf("signal source handler ran %d times (unsupported: expected 0)\n", atomic_load(&fired));
	check("signal source never fires and still cancels cleanly", atomic_load(&fired) == 0 && !timed_out);
	dispatch_release(ss);
	dispatch_release(canceled);
}

static void
test_main_queue(void)
{
	// as on Linux, dispatch_main() exits the main thread and workers then drain the main queue
	__block int step = 0;
	dispatch_async(dispatch_get_main_queue(), ^{
		check("main queue runs only once dispatch_main() is called", in_dispatch_main);
		step = 1;
	});
	// 1.5 s: past the point where a main thread that really exited would take the team down
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
		check("dispatch_after on the main queue 1.5 s into dispatch_main", step == 1);
		printf("%s\n", failures ? "haiku_basics: FAIL" : "haiku_basics: PASS");
		exit(failures ? 1 : 0);
	});
	usleep(100000);
	in_dispatch_main = 1;
	dispatch_main();
}

int
main(void)
{
	setvbuf(stdout, NULL, _IOLBF, 0);
	test_once();
	test_sync();
	test_global_queues();
	test_worker_stack();
	test_write_source();
	test_signal_source_unsupported();
	test_main_queue();
	return 1; // not reached: dispatch_main() does not return
}
