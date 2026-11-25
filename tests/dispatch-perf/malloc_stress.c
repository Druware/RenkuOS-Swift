/*!
 * @file malloc_stress.c
 * @brief Correctness check for libroot malloc under cross-thread use: 4 producer threads
 *        malloc/calloc/realloc random-size blocks, fill them with a pattern keyed to the block and
 *        hand them to 4 consumer threads through rings; the consumers verify the pattern and free.
 *        Meanwhile the main thread forks children that malloc and exit, checking fork safety
 *        while the heap locks are contended. Reports the team's memory (sum of the areas'
 *        ram_size) after a warm-up and at the end, to show leaks. Exits 0 when no block was
 *        corrupt, no fork child hung or failed and the team grew by less than 8 MiB.
 *
 * Built by build.sh into build/dispatch-perf/<name>/bin; run on the VM with
 * run-vm.sh <name> malloc_stress [seconds, default 60].
 */
#include <OS.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#define PAIRS 4
#define RING 256

struct ring { void *slot[RING]; };
static struct ring rings[PAIRS];
static int stop;
static long ops, bad;
// the gcc stdatomic.h in the sysroot does not take clang _Atomic types
#define atomic_load(p) __atomic_load_n(p, __ATOMIC_SEQ_CST)
#define atomic_store(p, v) __atomic_store_n(p, v, __ATOMIC_SEQ_CST)
#define atomic_exchange(p, v) __atomic_exchange_n(p, v, __ATOMIC_SEQ_CST)
#define atomic_fetch_add(p, v) __atomic_fetch_add(p, v, __ATOMIC_SEQ_CST)

static uint32_t
rnd(uint32_t *s)
{
	*s = *s * 1103515245 + 12345;
	return *s >> 8;
}

static void
fill(unsigned char *p, size_t n)
{
	// header: size, then a byte pattern derived from the address
	memcpy(p, &n, sizeof n);
	for (size_t i = sizeof n; i < n; i++) p[i] = (unsigned char)((uintptr_t)p + i);
}

static int
check(unsigned char *p)
{
	size_t n;
	memcpy(&n, p, sizeof n);
	if (n < sizeof n || n > 70000) return 0;
	for (size_t i = sizeof n; i < n; i++)
		if (p[i] != (unsigned char)((uintptr_t)p + i)) return 0;
	return 1;
}

static void *
producer(void *arg)
{
	struct ring *r = arg;
	uint32_t s = (uint32_t)(uintptr_t)arg;
	for (long i = 0; !atomic_load(&stop); i++) {
		uint32_t k = rnd(&s);
		size_t n = sizeof(size_t) + (k % 8 == 0 ? k % 65536 : k % 256);
		unsigned char *p;
		switch (k % 3) {
		case 0: p = malloc(n); break;
		case 1: p = calloc(1, n); break;
		default: p = realloc(malloc(16), n); break;
		}
		if (!p) { atomic_fetch_add(&bad, 1); continue; }
		fill(p, n);
		void **slot = &r->slot[i % RING];
		while (atomic_load(slot) && !atomic_load(&stop)) {
		}
		if (atomic_load(&stop)) { free(p); break; }
		atomic_store(slot, p);
	}
	return NULL;
}

static void *
consumer(void *arg)
{
	struct ring *r = arg;
	for (long i = 0;; i++) {
		void *p;
		void **slot = &r->slot[i % RING];
		while (!(p = atomic_exchange(slot, NULL))) {
			if (atomic_load(&stop) == 2) return NULL;
		}
		if (!check(p)) atomic_fetch_add(&bad, 1);
		free(p);
		atomic_fetch_add(&ops, 1);
	}
}

static size_t
team_ram(void)
{
	area_info info;
	ssize_t cookie = 0;
	size_t total = 0;
	while (get_next_area_info(B_CURRENT_TEAM, &cookie, &info) == B_OK) total += info.ram_size;
	return total;
}

int
main(int argc, char **argv)
{
	int seconds = argc > 1 ? atoi(argv[1]) : 60;
	pthread_t pt[PAIRS], ct[PAIRS];
	for (int i = 0; i < PAIRS; i++) {
		pthread_create(&ct[i], NULL, consumer, &rings[i]);
		pthread_create(&pt[i], NULL, producer, &rings[i]);
	}
	sleep(3);
	size_t ram0 = team_ram();
	long forks = 0, forkbad = 0;
	bigtime_t end = system_time() + (bigtime_t)seconds * 1000000;
	while (system_time() < end) {
		pid_t pid = fork();
		if (pid == 0) {
			// child: the heap must be usable after fork from a contended parent
			for (int i = 0; i < 1000; i++) free(malloc(i * 7 + 1));
			_exit(0);
		}
		int status;
		bigtime_t t = system_time();
		pid_t w;
		while ((w = waitpid(pid, &status, WNOHANG)) == 0 && system_time() - t < 10000000)
			usleep(1000);
		if (w != pid) { kill(pid, SIGKILL); waitpid(pid, &status, 0); forkbad++; }
		else if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) forkbad++;
		forks++;
		usleep(20000);
	}
	size_t ram1 = team_ram();
	atomic_store(&stop, 1);
	for (int i = 0; i < PAIRS; i++) pthread_join(pt[i], NULL);
	atomic_store(&stop, 2);
	for (int i = 0; i < PAIRS; i++) pthread_join(ct[i], NULL);
	long growth = (long)ram1 - (long)ram0;
	int ok = atomic_load(&bad) == 0 && forkbad == 0 && growth < 8 * 1024 * 1024;
	printf("malloc_stress: %ld cross-thread blocks in %d s, %ld bad, %ld forks (%ld bad), "
		"team RAM %zu KiB -> %zu KiB: %s\n", atomic_load(&ops), seconds, atomic_load(&bad),
		forks, forkbad, ram0 / 1024, ram1 / 1024, ok ? "PASS" : "FAIL");
	return ok ? 0 : 1;
}
