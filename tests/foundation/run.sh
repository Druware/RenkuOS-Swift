#!/bin/sh
# Cross-compile the swift-foundation tests here (encoding: JSON and property list Codable round
# trips; data: Data, UUID, URL, String encodings; files: FileManager in a temporary directory;
# process: ProcessInfo; dates: ISO 8601 and Date.FormatStyle, TimeZone, Locale, Calendar across
# DST; numbers: integer and floating-point format styles; predicate: #Predicate and #Expression
# through the host macro plugin) for aarch64-unknown-haiku with scripts/swiftc-haiku.sh, check
# them and the libraries for TLS relocations (runtime_loader rejects TLSDESC), copy them with the
# SDK's libraries in lib/ (Swift runtime, libdispatch, libFoundation*.so and lib_FoundationICU.so,
# which has the ICU data compiled in) to the RenkuOS-build VM, run each there and print its exit
# status, stdout and stderr. dates also runs a second time with TZ=Asia/Tokyo. Exits 0 only if
# every program exits 0, prints PASS and prints no FAIL line.
# Usage: run.sh [test...] (default: all of them).
# Needs: scripts/build-foundation-haiku.sh done, and the VM up
# (RenkuOS-on-Parallels/build-vm/vm-up.sh). Leaves nothing on the VM.
# HAIKU_TLS=native runs against the native-TLS SDK instead (scripts/haiku-arm64-flags.sh).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
. "$root/scripts/haiku-arm64-flags.sh"
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
readelf=$root/build/host-llvm/bin/llvm-readelf
out=$root/build/foundation-tests
remote=/boot/home/foundation-tests
tests=${*:-"encoding data files process dates numbers predicate"}

rm -rf "$out"
mkdir -p "$out/lib"
echo "== build"
for t in $tests; do
	"$root/scripts/swiftc-haiku.sh" -O "$here/$t.swift" -o "$out/$t"
done
cp "$root"/build/haiku-arm64$haiku_variant-sdk/usr/lib/swift/haiku/*.so "$out/lib/"
du -sh "$out/lib"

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
# run <name> <command line>: runs it in $remote, prints status and output, and fails the run
# unless it exits 0, prints PASS and prints no FAIL line. SIGKILL: a crashed team waits in
# debug_server.
run() {
	name=$1
	shift
	echo "-- $*"
	status=$("$ssh" "cd $remote && timeout -s KILL 120 $* > $name.out 2> $name.err; echo \$?")
	echo "exit status: $status"
	echo "[stdout]"
	"$ssh" "cat $remote/$name.out"
	echo "[stderr]"
	"$ssh" "cat $remote/$name.err"
	[ "$status" -eq 0 ] && "$ssh" "grep -qx PASS $remote/$name.out && ! grep -q FAIL $remote/$name.out" ||
		fail=1
}
for t in $tests; do
	case $t in
	process) run "$t" "env FOUNDATION_TEST=1 ./$t alpha 'beta gamma'" ;;
	dates)
		run "$t" "./$t"
		run "$t-tz" "env TZ=Asia/Tokyo ./$t Asia/Tokyo"
		;;
	*) run "$t" "./$t" ;;
	esac
done
"$ssh" "rm -rf $remote"
if [ "$fail" -eq 0 ]; then echo "== RESULT: PASS"; else echo "== RESULT: FAIL"; fi
exit "$fail"
