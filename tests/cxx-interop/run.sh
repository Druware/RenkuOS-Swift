#!/bin/sh
# Cross-compile the C++ interop cases for aarch64-unknown-haiku with scripts/swiftc-haiku.sh
# (-cxx-interoperability-mode=default) and Xcode's clang++, copy them with the SDK libraries in
# lib/ to the VM, run them there and print, per case, the exit status, stdout and stderr.
# Usage: run.sh [case...] (default: all of $cases below). Cases, each a program that prints its
# values, which this script compares with the expected lines below:
#   structs     a C++ struct with a constructor and methods (Types.h)
#   templates   class template instantiations through type aliases, a function template (Types.h)
#   stdtypes    std::string and std::vector both ways through CxxStdlib (Std.h)
#   modern      std::optional and std::expected with -Xcc -std=c++2b (Modern.h)
#   sharedref   a SWIFT_SHARED_REFERENCE foreign reference type, released to zero (Shape.h)
#   expose      a C++ main calling @_expose(Cxx) Swift functions, one internal, through the
#               generated header (-emit-clang-header-min-access internal)
#   exception   C++ (exception.cpp) that throws and catches on its own side, called from Swift
#   tls         thread_local and std::call_once (tls.cpp, Native.h) called from Swift; under the
#               default emulated TLS it links scripts/haiku-emutls-once.cpp (see its header)
# Exits 0 only if every case exits 0 and prints exactly its expected lines.
# Needs: scripts/build-stdlib-haiku.sh, build-libdispatch-haiku.sh done, and the VM up
# (RenkuOS-on-Parallels/build-vm/vm-up.sh).
# Leaves nothing on the VM.
# HAIKU_TLS=native runs against the native-TLS SDK instead (scripts/haiku-arm64-flags.sh).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
. "$root/scripts/haiku-arm64-flags.sh"
ssh=${HAIKU_SSH:+$root/scripts/ssh-host.sh}
ssh=${ssh:-$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh}
sysroot=$root/sysroot/haiku-$haiku_arch
sdk=$root/build/haiku-$haiku_arch$haiku_variant-sdk/usr
out=$root/build/cxx-interop$haiku_variant
remote=${HAIKU_REMOTE:-/boot/home}/cxx-interop
cases=${*:-"structs templates stdtypes modern sharedref expose exception tls"}

swiftc() { "$root/scripts/swiftc-haiku.sh" -cxx-interoperability-mode=default -I "$here" "$@"; }
# cxx <args>: Xcode's clang++ for Haiku with the SDK's swiftToCxx/ and swift/bridging headers.
cxx() {
	set -- --target=$haiku_cpu-unknown-haiku --sysroot="$sysroot" "$haiku_tls" -std=c++2b -O1 -fPIC \
		-I"$here" -I"$sdk/lib/swift" -I"$sdk/include" "$@"
	echo "+ xcrun clang++ $*"
	xcrun clang++ "$@"
}

rm -rf "$out"
mkdir -p "$out/lib"
echo "== build"
for c in $cases; do
	case $c in
	modern) swiftc -Xcc -std=c++2b "$here/modern.swift" -o "$out/modern" ;;
	expose)
		swiftc -parse-as-library -module-name Expose -emit-clang-header-path "$out/expose-Swift.h" \
			-Xfrontend -emit-clang-header-min-access -Xfrontend internal \
			-c "$here/expose.swift" -o "$out/expose.o"
		cxx -I"$out" -c "$here/expose-main.cpp" -o "$out/expose-main.o"
		swiftc "$out/expose.o" "$out/expose-main.o" -o "$out/expose" ;;
	exception)
		cxx -c "$here/exception.cpp" -o "$out/exception-cxx.o"
		swiftc "$here/exception.swift" "$out/exception-cxx.o" -o "$out/exception" ;;
	tls)
		cxx -c "$here/tls.cpp" -o "$out/tls-cxx.o"
		once=
		if [ -z "$haiku_variant" ]; then
			cxx -c "$root/scripts/haiku-emutls-once.cpp" -o "$out/haiku-emutls-once.o"
			once=$out/haiku-emutls-once.o
		fi
		# shellcheck disable=SC2086 # once is empty for the native-TLS SDK
		swiftc "$here/tls.swift" "$out/tls-cxx.o" $once -o "$out/tls" ;;
	structs | templates | stdtypes | sharedref) swiftc "$here/$c.swift" -o "$out/$c" ;;
	*) echo "unknown case: $c" >&2; exit 1 ;;
	esac
done
rm -f "$out"/*.o
cp "$sdk"/lib/swift/haiku/*.so "$out/lib/"

# expected <case>: prints the lines the case must print.
expected() {
	case $1 in
	structs) printf '%s\n' "count: 9" "doubled: 18" "copy: 8" ;;
	templates) printf '%s\n' "int pair: 42 40 2" "double pair: 1.75" "largest: 7 2.5" ;;
	stdtypes) printf '%s\n' "string: HELLO, HAIKU! 13" "vector: [1, 4, 9, 16] size 4" "sum: 30" ;;
	modern) printf '%s\n' "half 8: 4" "half 3: nil" "tenfold 4: true 40" "tenfold -1: false negative" ;;
	sharedref) printf '%s\n' "live inside: 1" "area: 12" "live after: 0" ;;
	expose) printf '%s\n' "fibonacci 10: 55" "fibonacci 50: 12586269025" "scaled: 42" ;;
	exception) printf '%s\n' "10 / 2: 5" "1 / 0: -1" "caught: division by zero" "7 / 7: 1" ;;
	tls) printf '%s\n' "thread_local: 1 2 3" "new thread: 1" "this thread: 4" \
		"inline thread_local: 1 2" "call_once runs: 1 1" ;;
	esac
}

echo "== run on $(PRINT_IP=1 "$ssh")"
"$ssh" "rm -rf $remote"
SCP=1 "$ssh" -q -r "$out" "vm:$remote"
fail=0
passed=0
# A crashed program is held by debug_server until someone answers its alert, so each run is
# killed after 15 s (timeout reports 137 then).
for c in $cases; do
	echo "-- $c"
	status=$("$ssh" "cd $remote && timeout -s KILL 15 ./$c > stdout 2> stderr; echo \$?")
	echo "exit status: $status"
	echo "[stdout]"
	got=$("$ssh" "cat $remote/stdout")
	echo "$got"
	echo "[stderr]"
	"$ssh" "cat $remote/stderr"
	if [ "$status" -eq 0 ] && [ "$got" = "$(expected "$c")" ]; then
		echo "PASS $c"
		passed=$((passed + 1))
	else
		echo "FAIL $c, expected:"
		expected "$c"
		fail=1
	fi
done
"$ssh" "rm -rf $remote"
echo "== $passed of $(echo $cases | wc -w | tr -d ' ') passed"
if [ "$fail" -eq 0 ]; then echo "== RESULT: PASS"; else echo "== RESULT: FAIL"; fi
exit "$fail"
