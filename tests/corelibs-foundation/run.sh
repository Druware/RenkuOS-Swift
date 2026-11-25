#!/bin/sh
# Cross-compile the swift-corelibs-foundation tests here (basics: NSString, NSNumber, NSArray,
# NSDictionary, JSONSerialization, NSRegularExpression, NotificationCenter; runloop:
# OperationQueue, Thread with its own RunLoop, RunLoop.main timers, DispatchQueue.main serviced by
# RunLoop.main; system: Process with a Pipe, FileHandle, Bundle.main, Host, ProcessInfo;
# formatters: NumberFormatter and DateFormatter in en_US and de_DE; xml: XMLParser and XMLDocument
# XPath; networking: URLSession against a local HTTP server) for aarch64-unknown-haiku with
# scripts/swiftc-haiku.sh, check them and the SDK's libraries for TLS relocations (runtime_loader
# rejects TLSDESC), copy them to the RenkuOS-build VM with every library they need in lib/: the
# SDK's (Swift runtime, libdispatch, swift-foundation, libFoundation*.so) and, for xml and
# networking, libxml2 and libcurl with the libraries they link from the sysroot (the hpkgs
# extract-sysroot.sh adds). Runs each there and prints its exit status, stdout and stderr; for
# networking with-server.sh starts `python3 -m http.server` on 127.0.0.1 there first and stops it
# afterwards.
# Exits 0 only if every program exits 0, prints PASS and prints no FAIL line.
# Usage: run.sh [test...] (default: all of them).
# Needs: scripts/build-corelibs-foundation-haiku.sh done, and the VM up
# (RenkuOS-on-Parallels/build-vm/vm-up.sh). Leaves nothing on the VM.
# HAIKU_TLS=native runs against the native-TLS SDK instead (scripts/haiku-arm64-flags.sh).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
. "$root/scripts/haiku-arm64-flags.sh"
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
readelf=$root/build/host-llvm/bin/llvm-readelf
syslib=$root/sysroot/haiku-arm64/boot/system/lib
out=$root/build/corelibs-foundation-tests
remote=/boot/home/corelibs-foundation-tests
tests=${*:-"basics runloop system formatters xml networking"}

rm -rf "$out"
mkdir -p "$out/lib"
echo "== build"
for t in $tests; do
	"$root/scripts/swiftc-haiku.sh" -O "$here/$t.swift" -o "$out/$t"
done
echo "== TLS relocations"
tls=0
for f in "$out"/* "$root"/build/haiku-arm64$haiku_variant-sdk/usr/lib/swift/haiku/*.so; do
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
cp "$root"/build/haiku-arm64$haiku_variant-sdk/usr/lib/swift/haiku/*.so "$out/lib/"
for l in libxml2.so.16 libiconv.so.2 libcurl.so.4 libnghttp2.so.14 libssh2.so.1 libssl.so.3 \
	libcrypto.so.3 libpsl.so.5 libidn.so.12 libintl.so.8 libunistring.so.5; do
	cp -L "$syslib/$l" "$out/lib/"
done
du -sh "$out/lib"
mkdir "$out/www"
echo "hello from RenkuOS" > "$out/www/hello.txt"
cp "$here/with-server.sh" "$out/"

echo "== run on $(PRINT_IP=1 "$ssh")"
"$ssh" "rm -rf $remote"
SCP=1 "$ssh" -q -r "$out" "vm:$remote"
fail=0
# run <name> <command line>: runs it in $remote, prints status and output, and fails the run
# unless it exits 0, prints PASS and prints no FAIL line. SIGKILL: a crashed team waits in
# debug_server. $wrap, if set, is put in front of the timeout command.
wrap=
run() {
	name=$1
	shift
	echo "-- $wrap $*"
	status=$("$ssh" "cd $remote && $wrap timeout -s KILL 120 $* > $name.out 2> $name.err; echo \$?")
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
	networking)
		port=$((18000 + $$ % 1000))
		wrap="sh with-server.sh $port"
		run "$t" "./$t $port"
		wrap=
		echo "[http.server log]"
		"$ssh" "cat $remote/http.log"
		;;
	*) run "$t" "./$t" ;;
	esac
done
"$ssh" "rm -rf $remote"
if [ "$fail" -eq 0 ]; then echo "== RESULT: PASS"; else echo "== RESULT: FAIL"; fi
exit "$fail"
