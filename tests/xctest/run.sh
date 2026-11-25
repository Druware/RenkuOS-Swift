#!/bin/sh
## @file run.sh
## @brief Cross-compile xctests.swift against the SDK's XCTest and run its cases on the VM.
##
## Builds xctests.swift with scripts/swiftc-haiku.sh (XCTest is found and autolinked with no
## flags), copies it with the SDK's libraries in lib/ to a per-run scratch directory on the VM,
## and runs one XCTest class per case through XCTest's command-line filter:
##   pass    XCTAssertEqual, XCTAssertThrowsError, XCTUnwrap: 3 tests, 0 failures, exit 0;
##   fail    one passing and one failing XCTAssertEqual: 2 tests, 1 failure, exit 1, and the
##           failure message printed;
##   setup   setUp before and tearDown after each of two tests, in order;
##   async   an async test (asyncTest) with Task.sleep, a TaskGroup and an actor;
##   expect  XCTestExpectation fulfilled from a Dispatch queue, with wait(for:timeout:).
## Prints each case's exit status and output; exits 0 only if every case behaves as listed.
## Usage: run.sh [case...] (default: all of them).
## Needs: scripts/build-xctest-haiku.sh done, and the VM up (VM=RenkuOS-swift-test for that one).
## HAIKU_TLS=native runs against the native-TLS SDK instead (scripts/haiku-arm64-flags.sh).
## Leaves nothing on the VM.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
. "$root/scripts/haiku-arm64-flags.sh"
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
out=$root/build/xctest-tests$haiku_variant
remote=/boot/home/xctest-tests.$$
cases=${*:-"pass fail setup async expect"}

rm -rf "$out"
mkdir -p "$out/lib"
echo "== build"
"$root/scripts/swiftc-haiku.sh" -module-name XCTests "$here/xctests.swift" -o "$out/xctests"
cp "$root"/build/haiku-arm64$haiku_variant-sdk/usr/lib/swift/haiku/*.so "$out/lib/"
"$root/build/host-llvm/bin/llvm-readelf" -d "$out/xctests" | grep -F libXCTest.so

echo "== run on $(PRINT_IP=1 "$ssh"):$remote"
trap '"$ssh" "rm -rf $remote" || echo "could not remove $remote from the VM" >&2' EXIT
"$ssh" "rm -rf $remote"
SCP=1 "$ssh" -q -r "$out" "vm:$remote"
fail=""
# check <case> <class> <expected status> <grep -F pattern...>: runs that class, prints its status
# and output, and fails the case unless the status matches and every pattern is in the output.
# SIGKILL: a crashed team waits in debug_server.
check() {
	c=$1 class=$2 want=$3
	shift 3
	echo "== case $c"
	status=$("$ssh" "cd $remote && timeout -s KILL 120 ./xctests XCTests.$class > $c.log 2>&1; echo \$?") ||
		status="ssh failed"
	"$ssh" "cat $remote/$c.log" > "$out/$c.log"
	cat "$out/$c.log"
	echo "exit status: $status (want $want)"
	ok=1
	[ "$status" = "$want" ] || ok=0
	for p; do
		grep -qF -- "$p" "$out/$c.log" || { echo "missing: $p"; ok=0; }
	done
	[ "$ok" -eq 1 ] || fail="$fail $c"
}
for c in $cases; do
	case $c in
	pass) check pass PassTests 0 "Executed 3 tests, with 0 failures" ;;
	fail) check fail FailTests 1 "Executed 2 tests, with 1 failure" "XCTAssertEqual failed" \
		"deliberate failure" "testFails' failed" "testPasses' passed" ;;
	setup) check setup SetUpTests 0 "Executed 2 tests, with 0 failures" "tearDown 2" ;;
	async) check async AsyncTests 0 "Executed 1 test, with 0 failures" ;;
	expect) check expect ExpectationTests 0 "Executed 1 test, with 0 failures" ;;
	*) echo "unknown case $c" >&2; fail="$fail $c" ;;
	esac
done
echo "logs: $out/*.log"
if [ -z "$fail" ]; then echo "== RESULT: PASS"; else echo "== RESULT: FAIL:$fail"; exit 1; fi
