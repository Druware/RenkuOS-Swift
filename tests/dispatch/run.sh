#!/bin/sh
# Cross-compile libdispatch C tests (a subset of swift-corelibs-libdispatch/tests plus the
# RenkuOS ones here) with -fblocks for aarch64-unknown-haiku, run each on the RenkuOS-build VM
# and print its exit status and output. Usage: run.sh [test...] (default: all of $tests below).
# haiku_stress is heavy: run it only when the VM is otherwise idle.
# Needs: libdispatch installed in the SDK by scripts/build-libdispatch-haiku.sh, and the VM up
# (RenkuOS-on-Parallels/build-vm/vm-up.sh). Leaves nothing on the VM.
# HAIKU_TLS=native runs against the native-TLS SDK instead (scripts/haiku-arm64-flags.sh).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
bin=$root/build/host-llvm/bin
sysroot=$root/sysroot/haiku-arm64
up=$root/swift-corelibs-libdispatch/tests
. "$root/scripts/haiku-arm64-flags.sh"
dispatch=$root/build/libdispatch-haiku-arm64$haiku_variant
sdk=$root/build/haiku-arm64$haiku_variant-sdk/usr/lib/swift
out=$dispatch/tests
remote=/boot/home/dispatch-tests
# dispatch_concur is left out: after its global and concurrent cases it calls
# dispatch_queue_set_width() on a serial queue, which libdispatch 6.4.3 rejects with
# DISPATCH_CLIENT_CRASH on every platform (upstream keeps it in EXTENDED_TEST_SUITE).
upstream="dispatch_apply dispatch_after dispatch_timer dispatch_group dispatch_sema
	dispatch_io dispatch_read dispatch_read2 dispatch_io_pipe dispatch_select dispatch_data
	dispatch_queue_finalizer dispatch_api"
tests=${*:-"$upstream haiku_basics haiku_stress"}

# -lbsd: the upstream helpers use kqueue() and fts(3), which Haiku keeps in libbsd.
# include-fix: the stdatomic.h workaround from build-libdispatch-haiku.sh.
# tests-inc/dispatch -> private/ gives the tests that need them <dispatch/private.h> and friends.
cflags="-O1 -fblocks -Wall -Wno-deprecated-declarations -DLENIENT_DEADLINES=1 -DHAVE_CONFIG_H
	$haiku_tls -I$sdk -I$sdk/Block -I$dispatch/tests-inc -I$up -I$dispatch/build
	-isystem $dispatch/include-fix"
ldflags="$haiku_ldflags -L$sdk/haiku -ldispatch -lBlocksRuntime -lbsd"

cc() {
	echo "+ xcrun clang -target aarch64-unknown-haiku --sysroot=$sysroot --ld-path=$bin/ld.lld $*"
	# shellcheck disable=SC2086 # cflags and ldflags hold several words
	xcrun clang -target aarch64-unknown-haiku --sysroot="$sysroot" --ld-path="$bin/ld.lld" "$@"
}

rm -rf "$out"
mkdir -p "$out/lib" "$dispatch/tests-inc"
ln -sfn "$root/swift-corelibs-libdispatch/private" "$dispatch/tests-inc/dispatch"
cp "$sdk/haiku/libdispatch.so" "$sdk/haiku/libBlocksRuntime.so" "$out/lib/"
echo "== build"
# shellcheck disable=SC2086
cc $cflags -c "$up/bsdtests.c" -o "$out/bsdtests.o"
# shellcheck disable=SC2086
cc $cflags -c "$up/dispatch_test.c" -o "$out/dispatch_test.o"
for t in $tests; do
	src=$up/$t.c
	[ -f "$here/$t.c" ] && src=$here/$t.c
	# shellcheck disable=SC2086
	cc $cflags "$src" "$out/bsdtests.o" "$out/dispatch_test.o" $ldflags -lm -o "$out/$t"
done

echo "== run on $(PRINT_IP=1 "$ssh")"
"$ssh" "rm -rf $remote"
SCP=1 "$ssh" -q -r "$out" "vm:$remote"
failed=
for t in $tests; do
	echo "-- $t"
	# NOLEAKS: bsdtests would otherwise try to run leaks(1). The timeout catches hangs; it
	# must be SIGKILL, since dispatch blocks SIGTERM and a crashed team waits in debug_server.
	# The remote command exits non-zero if the test did or printed a FAIL line.
	"$ssh" "cd $remote && NOLEAKS=1 timeout -s KILL 120 ./$t > $t.out 2>&1; s=\$?;
		echo \"exit status: \$s\"; cat $t.out; [ \$s -eq 0 ] && ! grep -q FAIL $t.out" ||
		failed="$failed $t"
done
"$ssh" "rm -rf $remote"
[ -z "$failed" ] || { echo "== FAILED:$failed"; exit 1; }
echo "== RESULT: PASS"
