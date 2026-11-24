/* No TLS: checks that the cross toolchain makes a binary RenkuOS will run. */
#include <stdio.h>

int main(void)
{
	puts("hello from aarch64-unknown-haiku");
	return 0;
}
