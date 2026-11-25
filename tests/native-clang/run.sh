#!/bin/sh
# Prove the cross-built toolchain (scripts/build-llvm-haiku.sh) works natively on RenkuOS: copy
# its bin/, clang resource dir and headers with the sources here to a scratch directory on the
# RenkuOS-build VM, then, on the VM with that clang (cases.sh), compile, link and run:
#   version  clang --version and the driver's defaults (emulated TLS, its own ld.lld, 2 PT_LOADs);
#   a        C hello world;
#   b        C with pthreads and __thread, in an executable and in a shared library;
#   c        C++ with iostream, exceptions, std::thread, thread_local with a destructor, atomics;
#   d        C with <stdatomic.h> and an _Atomic pointer (clang's headers, not GCC's builtins);
#   e        one real compile: LLVM's lib/Support/APFloat.cpp to a .o at -O2, timed.
# Only the VM's own system headers and libraries are used. Every compile is single-threaded (the
# VM is shared). Prints each case's commands, clang -v output and exit status; exits 0 only if
# every case exits 0. Usage: run.sh [case...] (default: all of them).
# CLANG=<path on the VM> tests a clang already installed there instead (e.g.
# /boot/system/develop/tools/swift/bin/clang from the swift_lang_bin package): only LLVM's headers
# (for e) are copied, and the other tools come from the directory that clang resolves to.
# Needs: scripts/build-llvm-haiku.sh done, and the VM up (RenkuOS-on-Parallels/build-vm/vm-up.sh).
# Leaves nothing on the VM.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
prefix=$root/build/haiku-arm64-toolchain/usr
out=$root/build/native-clang-tests
remote=/boot/home/native-clang-tests
cases=${*:-"version a b c d e"}
clang=${CLANG:-}

[ -n "$clang" ] || [ -x "$prefix/bin/clang" ] ||
	{ echo "no $prefix/bin/clang: run scripts/build-llvm-haiku.sh" >&2; exit 1; }
rm -rf "$out"
mkdir -p "$out"
cp "$here"/*.c "$here"/*.h "$here"/*.cpp "$here/cases.sh" "$out/"
cp "$root/llvm-project/llvm/lib/Support/APFloat.cpp" "$out/"

echo "== copy to $(PRINT_IP=1 "$ssh"):$remote"
trap '"$ssh" "rm -rf $remote" || echo "could not remove $remote from the VM" >&2' EXIT
"$ssh" "rm -rf $remote && mkdir -p $remote/toolchain"
# tar keeps clang++, ld.lld and the binutils as the symlinks they are installed as, and
# --no-xattrs leaves out macOS metadata that Haiku's tar would warn about.
if [ -n "$clang" ]; then
	tar --no-xattrs -C "$prefix" -cf - include | "$ssh" "tar -C $remote/toolchain -xf -"
else
	tar --no-xattrs -C "$prefix" -cf - bin lib/clang include | "$ssh" "tar -C $remote/toolchain -xf -"
fi
tar --no-xattrs -C "$out" -cf - . | "$ssh" "tar -C $remote -xf -"
"$ssh" "du -sh $remote/toolchain"

fail=""
for c in $cases; do
	echo "== case $c"
	# SIGKILL: a crashed team waits in debug_server.
	status=$("$ssh" "cd $remote && CLANG=$clang timeout -s KILL 1200 sh cases.sh $c > $c.log 2>&1; echo \$?") ||
		status="ssh failed"
	"$ssh" "cat $remote/$c.log"
	echo "exit status: $status"
	[ "$status" = 0 ] || fail="$fail $c"
done
if [ -z "$fail" ]; then echo "== RESULT: PASS"; else echo "== RESULT: FAIL:$fail"; exit 1; fi
