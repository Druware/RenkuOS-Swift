#!/bin/sh
# Cross-compile the Swift Concurrency and Dispatch overlay tests here (parallel: TaskGroup on
# more than one thread; actor: actor isolation; waiting: Task.sleep, continuations, cancellation,
# AsyncStream; mainactor: @MainActor from async main; dispatch: the Dispatch overlay) for
# aarch64-unknown-haiku with scripts/swiftc-haiku.sh, check them and the libraries for TLS
# relocations (runtime_loader rejects TLSDESC), copy them with the Swift runtime, libdispatch.so
# and libBlocksRuntime.so in lib/ to the RenkuOS-build VM, run each there and print its exit
# status, stdout and stderr. Exits 0 only if every program prints PASS and exits 0.
# Usage: run.sh [test...] (default: all of them).
# Needs: scripts/build-stdlib-haiku.sh and scripts/build-libdispatch-haiku.sh done (see the
# latter's header for the order), and the VM up (RenkuOS-on-Parallels/build-vm/vm-up.sh).
# Leaves nothing on the VM.
# HAIKU_TLS=native runs against the native-TLS SDK instead (scripts/haiku-arm64-flags.sh).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
. "$root/scripts/haiku-arm64-flags.sh"
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
readelf=$root/build/host-llvm/bin/llvm-readelf
out=$root/build/concurrency
remote=/boot/home/concurrency-tests
tests=${*:-"parallel actor waiting mainactor dispatch"}

rm -rf "$out"
mkdir -p "$out/lib"
echo "== build"
for t in $tests; do
	"$root/scripts/swiftc-haiku.sh" -O "$here/$t.swift" -o "$out/$t"
done
# The SDK's haiku/ holds the stdlib and the libdispatch install (libdispatch.so,
# libBlocksRuntime.so, libswiftDispatch.so).
cp "$root"/build/haiku-arm64$haiku_variant-sdk/usr/lib/swift/haiku/*.so "$out/lib/"

echo "== TLS relocations"
tls=0
for f in "$out"/* "$out"/lib/*.so; do
	[ -f "$f" ] || continue
	if "$readelf" -r "$f" | grep R_AARCH64_TLS; then
		echo "-- ${f#"$out"/}: has the TLS relocations above"
		tls=1
	fi
done
# The native-TLS variant expects them: its runtime_loader applies TLSDESC.
[ "$tls" -eq 0 ] || [ -n "$haiku_variant" ] ||
	{ echo "TLS relocations found, runtime_loader would reject them" >&2; exit 1; }
[ "$tls" -eq 1 ] || echo "none"

echo "== run on $(PRINT_IP=1 "$ssh")"
"$ssh" "rm -rf $remote"
SCP=1 "$ssh" -q -r "$out" "vm:$remote"
fail=0
for t in $tests; do
	echo "-- $t"
	# SIGKILL: dispatch blocks SIGTERM, and a crashed team waits in debug_server.
	status=$("$ssh" "cd $remote && timeout -s KILL 120 ./$t > $t.out 2> $t.err; echo \$?")
	echo "exit status: $status"
	echo "[stdout]"
	"$ssh" "cat $remote/$t.out"
	echo "[stderr]"
	"$ssh" "cat $remote/$t.err"
	[ "$status" -eq 0 ] && "$ssh" "grep -qx PASS $remote/$t.out" || fail=1
done
"$ssh" "rm -rf $remote"
if [ "$fail" -eq 0 ]; then echo "== RESULT: PASS"; else echo "== RESULT: FAIL"; fi
exit "$fail"
