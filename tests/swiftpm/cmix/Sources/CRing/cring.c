#include "cring.h"

static _Thread_local int pushes;

void cring_init(cring *ring)
{
	ring->head = 0;
	ring->count = 0;
}

void cring_push(cring *ring, int value)
{
	ring->items[(ring->head + ring->count) % CRING_CAPACITY] = value;
	if (ring->count < CRING_CAPACITY)
		ring->count++;
	else
		ring->head = (ring->head + 1) % CRING_CAPACITY;
	pushes++;
}

int cring_sum(const cring *ring)
{
	int sum = 0;
	for (int i = 0; i < ring->count; i++)
		sum += ring->items[(ring->head + i) % CRING_CAPACITY];
	return sum;
}

int cring_pushes_on_this_thread(void)
{
	return pushes;
}
