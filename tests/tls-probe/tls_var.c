/* The thread-local variable: linked into the executable (tls_exe) or built as libtlsprobe.so (tls_lib).
   Not named tls_*: libroot exports tls_address() etc., and a library defining one would interpose it. */
__thread int probe_counter = 7;

int probe_bump(int n)
{
	probe_counter += n;
	return probe_counter;
}

int *probe_address(void)
{
	return &probe_counter;
}
