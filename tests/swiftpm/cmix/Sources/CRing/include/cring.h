/* A fixed-size ring buffer of ints, in C. */
#ifndef CRING_H
#define CRING_H

#define CRING_CAPACITY 4

typedef struct {
	int items[CRING_CAPACITY];
	int head;
	int count;
} cring;

void cring_init(cring *ring);
/* Adds value, dropping the oldest item when full. */
void cring_push(cring *ring, int value);
int cring_sum(const cring *ring);
/* The number of cring_push calls on this thread: a _Thread_local counter (emulated TLS). */
int cring_pushes_on_this_thread(void);

#endif
