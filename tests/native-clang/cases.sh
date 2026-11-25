#!/bin/sh
# Runs on the RenkuOS VM, in the scratch directory tests/native-clang/run.sh copies here: one case
# per call (cases.sh <version|a|b|c|d|e>), with the cross-built toolchain in ./toolchain (or the
# clang in $CLANG and the toolchain it resolves to) and nothing but the VM's own headers and
# libraries (/boot/system/develop/headers, /boot/system/lib); e also uses LLVM's headers in
# ./toolchain/include.
# Prints every command before it runs; exits non-zero on the first failure.
set -eu
cc=${CLANG:-$PWD/toolchain/bin/clang}
tc=$(dirname "$(dirname "$(readlink -f "$cc")")")
cxx=$tc/bin/clang++
readelf=$tc/bin/llvm-readelf

x() {
	echo "+ $*"
	"$@"
}

# check_elf <file>: runtime_loader today rejects TLSDESC relocations and lld's default four
# PT_LOADs, so the driver's defaults must give neither.
check_elf() {
	if "$readelf" -r "$1" | grep TLSDESC; then
		echo "FAIL: $1 has TLSDESC relocations"
		return 1
	fi
	loads=$("$readelf" -lW "$1" | grep -c '^ *LOAD')
	echo "$1: $loads PT_LOADs, no TLSDESC relocations"
	[ "$loads" -eq 2 ] || { echo "FAIL: $1 has $loads PT_LOADs, want 2"; return 1; }
}

case $1 in
version)
	x "$cc" --version
	# The driver defaults the patch sets: emulated TLS, ld.lld from next to clang, the loader's
	# segment layout.
	"$cc" -### hello.c -o hello > driver.txt 2>&1
	cat driver.txt
	grep -q '"-femulated-tls"' driver.txt || { echo "FAIL: no -femulated-tls by default"; exit 1; }
	grep -qF "\"$tc/bin/ld.lld\"" driver.txt || { echo "FAIL: not linking with $tc/bin/ld.lld"; exit 1; }
	grep -q '"--no-rosegment" "-z" "norelro"' driver.txt ||
		{ echo "FAIL: no --no-rosegment -z norelro"; exit 1; }
	;;
a)
	x "$cc" -v hello.c -o hello
	check_elf hello
	x ./hello
	;;
b)
	x "$cc" -v -O1 -pthread tls_main.c tls_var.c -o tls_exe
	check_elf tls_exe
	x ./tls_exe
	mkdir -p lib # runtime_loader searches %A/lib by default
	x "$cc" -O1 -fPIC -shared tls_var.c -o lib/libtlsvar.so
	check_elf lib/libtlsvar.so
	x "$cc" -O1 -pthread tls_main.c -Llib -ltlsvar -o tls_lib
	check_elf tls_lib
	x ./tls_lib
	;;
c)
	x "$cxx" -v -O1 -std=c++17 cxx.cpp -o cxx
	check_elf cxx
	x ./cxx
	;;
d)
	x "$cc" -v -c atomic.c -o atomic.o 2> atomic.v || { cat atomic.v; exit 1; }
	cat atomic.v
	# GCC's builtin headers (its stdatomic.h rejects _Atomic pointers) must not be searched.
	if sed -n '/<...> search starts/,/End of search/p' atomic.v | grep -E 'gcc.*/include(-fixed)?$'; then
		echo "FAIL: GCC's builtin header directory is on the search path"
		exit 1
	fi
	x "$cc" atomic.o -o atomic
	check_elf atomic
	x ./atomic
	;;
e)
	start=$(date +%s)
	x "$cxx" -v -std=c++17 -O2 -DNDEBUG -I"$PWD/toolchain/include" -c APFloat.cpp -o APFloat.o
	echo "compile time: $(( $(date +%s) - start )) s"
	"$readelf" -h APFloat.o | grep -E 'Class|Machine|Type'
	ls -l APFloat.cpp APFloat.o
	;;
*)
	echo "unknown case $1" >&2
	exit 2
	;;
esac
