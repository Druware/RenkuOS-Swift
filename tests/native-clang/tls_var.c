/* Case b: a __thread variable in a shared library (dynamic TLS) and in the executable. */
#include "tls.h"

__thread int lib_counter;

int lib_bump(void) { return ++lib_counter; }
