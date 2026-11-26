#!/bin/sh
# Cross-compile hello.swift, smoke.swift, optional.swift (Synchronization and _Concurrency) and
# platform.swift (errno, POSIXErrorCode, CLongDouble, executable path, async main) for
# aarch64-unknown-haiku with scripts/swiftc-haiku.sh, check the Swift errno values against the C
# headers in the sysroot, check the programs and the Swift runtime libraries for TLS relocations
# (runtime_loader rejects TLSDESC), copy them with the libraries in lib/ (the stdlib and, since
# _Concurrency runs on libdispatch, libdispatch.so and libBlocksRuntime.so) to the RenkuOS-build VM,
# run them there and print, per case, the exit status, stdout and stderr. Exits 0 only if hello
# runs, smoke prints PASS and exits 0, smoke --trap dies on the integer overflow, and optional
# and platform print PASS and exit 0.
# Needs: scripts/build-stdlib-haiku.sh and scripts/build-libdispatch-haiku.sh done, and the VM
# up (RenkuOS-on-Parallels/build-vm/vm-up.sh).
# Leaves nothing on the VM.
# HAIKU_TLS=native runs against the native-TLS SDK instead (scripts/haiku-arm64-flags.sh).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
. "$root/scripts/haiku-arm64-flags.sh"
ssh=${HAIKU_SSH:+$root/scripts/ssh-host.sh}
ssh=${ssh:-$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh}
readelf=$root/build/host-llvm/bin/llvm-readelf
out=$root/build/swift-hello
remote=${HAIKU_REMOTE:-/boot/home}/swift-hello

rm -rf "$out"
mkdir -p "$out/lib"
echo "== build"
"$root/scripts/swiftc-haiku.sh" "$here/hello.swift" -o "$out/hello"
"$root/scripts/swiftc-haiku.sh" "$here/smoke.swift" -o "$out/smoke"
"$root/scripts/swiftc-haiku.sh" "$here/optional.swift" -o "$out/optional"
"$root/scripts/swiftc-haiku.sh" -parse-as-library "$here/platform.swift" -o "$out/platform"
cp "$root"/build/haiku-$haiku_arch$haiku_variant-sdk/usr/lib/swift/haiku/*.so "$out/lib/"

echo "== errno values in the Glibc overlay against <errno.h>"
# Every constant in ErrnoConstants.swift and every Haiku POSIXErrorCode case becomes a C
# _Static_assert, compiled against the sysroot; clang fails on the first value that differs.
platform=$root/swift/stdlib/public/Platform
errno_asserts() {
	echo '#include <errno.h>'
	sed -nE 's/^public var (E[A-Z0-9]+): Int32 \{ return (.+) \}.*/_Static_assert(\1 == (\2), "\1");/p' \
		"$platform/ErrnoConstants.swift" | sed 's/Int32\.min/INT_MIN/g'
	sed -n '/^#elseif os(Haiku)/,/^}/p' "$platform/POSIXError.swift" |
		sed -nE 's/^ *case (E[A-Z0-9]+) *= (-?[0-9]+)$/_Static_assert(\1 == (\2), "POSIXErrorCode.\1");/p'
}
errno_asserts |
	xcrun clang -target $haiku_cpu-unknown-haiku --sysroot="$root/sysroot/haiku-$haiku_arch" -fsyntax-only -x c -
echo "$(errno_asserts | grep -c _Static_assert) values match"

echo "== TLS relocations"
tls=0
for f in "$out/hello" "$out/smoke" "$out/optional" "$out/platform" "$out"/lib/*.so; do
	if "$readelf" -r "$f" | grep -E "$haiku_tls_relocs"; then
		echo "-- ${f#"$out"/}: has the TLS relocations above"
		tls=1
	else
		echo "-- ${f#"$out"/}: none"
	fi
done
# The native-TLS variant expects them: its runtime_loader applies TLSDESC.
[ "$tls" -eq 0 ] || [ -n "$haiku_variant" ] ||
	{ echo "TLS relocations found, runtime_loader would reject them" >&2; exit 1; }

echo "== run on $(PRINT_IP=1 "$ssh")"
"$ssh" "rm -rf $remote"
SCP=1 "$ssh" -q -r "$out" "vm:$remote"
fail=0
# run <expected: zero|nonzero> <command line>: runs it in $remote, prints status and output.
# A crashed program is held by debug_server until someone answers its alert, so each run is
# killed after 15 s (timeout reports 137 then).
run() {
	expect=$1
	shift
	echo "-- $*"
	status=$("$ssh" "cd $remote && timeout -s KILL 15 ./$* > stdout 2> stderr; echo \$?")
	echo "exit status: $status"
	echo "[stdout]"
	"$ssh" "cat $remote/stdout"
	echo "[stderr]"
	"$ssh" "cat $remote/stderr"
	case $expect in
	zero) [ "$status" -eq 0 ] || fail=1 ;;
	nonzero) [ "$status" -ne 0 ] || fail=1 ;;
	esac
}
run zero hello
run zero smoke alpha
"$ssh" "grep -qx PASS $remote/stdout" || fail=1
run nonzero smoke --trap
echo "[debug_server in syslog]"
"$ssh" "tail -n 40 /var/log/syslog | grep -A1 'debug_server: Thread' | tail -n 2" || true
run zero optional
"$ssh" "grep -qx PASS $remote/stdout" || fail=1
run zero platform "$remote/platform"
"$ssh" "grep -qx PASS $remote/stdout" || fail=1
"$ssh" "rm -rf $remote"
if [ "$fail" -eq 0 ]; then echo "== RESULT: PASS"; else echo "== RESULT: FAIL"; fi
exit "$fail"
