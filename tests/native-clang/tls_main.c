/* Case b: each of four pthreads bumps its own copy of a __thread counter in the executable and
 * one in libtlsvar.so (or tls_var.c linked in); every thread must see only its own increments. */
#include <pthread.h>
#include <stdio.h>
#include "tls.h"

enum { THREADS = 4, BUMPS = 1000 };
static __thread int exe_counter;

static void *worker(void *arg) {
	int lib = 0;
	for (int i = 0; i < BUMPS; i++) {
		exe_counter++;
		lib = lib_bump();
	}
	*(int *)arg = (exe_counter == BUMPS && lib == BUMPS);
	return NULL;
}

int main(void) {
	pthread_t t[THREADS];
	int ok[THREADS];
	for (int i = 0; i < THREADS; i++)
		if (pthread_create(&t[i], NULL, worker, &ok[i]) != 0) {
			printf("FAIL: pthread_create\n");
			return 1;
		}
	for (int i = 0; i < THREADS; i++) {
		pthread_join(t[i], NULL);
		if (!ok[i]) {
			printf("FAIL: thread %d saw another thread's TLS\n", i);
			return 1;
		}
	}
	if (exe_counter != 0 || lib_bump() != 1) {
		printf("FAIL: main thread's TLS was touched\n");
		return 1;
	}
	printf("PASS: %d threads x %d bumps, executable and library TLS\n", THREADS, BUMPS);
	return 0;
}
