/* Bumps the thread-local counter from several threads; each must see its own copy, starting at 7. */
#include <pthread.h>
#include <stdio.h>

int probe_bump(int n);
int *probe_address(void);

enum { THREADS = 4, ROUNDS = 1000, INITIAL = 7 };

static void *worker(void *arg)
{
	long id = (long)arg;
	int value = 0;
	for (int i = 0; i < ROUNDS; i++)
		value = probe_bump(1);
	int ok = value == INITIAL + ROUNDS;
	printf("thread %ld: value %d at %p: %s\n", id, value, (void *)probe_address(), ok ? "ok" : "WRONG");
	return (void *)(long)ok;
}

int main(void)
{
	pthread_t threads[THREADS];
	int failures = 0;

	printf("main: value %d at %p\n", probe_bump(0), (void *)probe_address());
	for (long i = 0; i < THREADS; i++) {
		if (pthread_create(&threads[i], NULL, worker, (void *)i) != 0) {
			puts("pthread_create failed");
			return 2;
		}
	}
	for (int i = 0; i < THREADS; i++) {
		void *ok;
		pthread_join(threads[i], &ok);
		failures += !(long)ok;
	}
	int value = probe_bump(0);
	printf("main: value after threads %d: %s\n", value, value == INITIAL ? "ok" : "WRONG");
	failures += value != INITIAL;
	puts(failures ? "FAIL" : "PASS");
	return failures != 0;
}
