#!/bin/sh
# Check that the Swift toolchain installed on RenkuOS gives WebKit's CMake build what it needs to
# enable Swift with C++ interop (notes/06-cxx-interop-plan.md, steps 7 and 8): copy the sources
# here to a scratch directory on the VM and, there, with /boot/system/bin/swiftc (swift-driver),
# the toolchain's clang and clang++ and the VM's own cmake and ninja (cases.sh), run:
#   target-info  swiftc -print-target-info, with and without -target: valid JSON (read with
#                CMake's string(JSON), as WebKit reads it) for aarch64-unknown-haiku whose
#                runtimeResourcePath and runtimeLibraryPaths are directories, with swiftToCxx/;
#   typecheck    -typecheck of a three-file module with WEBKIT_SWIFT_CXX_INTEROP_FLAGS;
#   header       -emit-clang-header-path with -emit-clang-header-min-access internal, as WebKit's
#                header macro passes them; the header must compile with clang++ -std=c++2b;
#   batch        -enable-batch-mode -driver-batch-count 2 on three files: two frontend jobs;
#   flags        the module built as a shared library with WebKit's non-Apple shared Swift flags
#                (language mode 6, upcoming features, -Werror groups, concurrency, macros);
#   cmake        cmake/: a LANGUAGES C CXX Swift project with CMP0157 NEW, which runs our copy of
#                WebKit's _WEBKIT_DETECT_SWIFT_CXX_INTEROP_SUPPORT and reports COMPILER_IS_CLANG,
#                configured, built with ninja and run, without and with CMAKE_Swift_COMPILER_TARGET;
#   mixed        mixed/: a C++ library, a Swift library that calls it through its own module map
#                and VFS overlay, and a C++ program that calls the Swift library through its
#                generated header (step 8), built in one cmake --build; the output must be exactly
#                the expected lines; touching a Swift file must rerun the header command, and a
#                new exposed function must rewrite the header and recompile the C++ including it;
#   mixed-native the same with native TLS (-fno-emulated-tls) for its C and C++ code and without
#                haiku-emutls-once.o; needs a TLSDESC-capable runtime_loader, so it is not in the
#                default list (like HAIKU_TLS=native elsewhere): run.sh mixed-native.
# A case fails if swiftc falls back to the legacy driver. Prints each case's commands and output;
# keeps each case's log in build/webkit-probe/<case>.log; exits 0 only if every case exits 0.
# Usage: run.sh [case...] (default: all but mixed-native). SWIFTC=<path on the VM> picks another swiftc
# (default /boot/system/bin/swiftc, from the swift_lang_bin package).
# Needs: the swift_lang_bin package and cmake and ninja installed on the VM, and the VM up
# (RenkuOS-on-Parallels/build-vm; VM=RenkuOS-swift-test picks that VM).
# Leaves nothing on the VM. The scratch directory there is per run.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
out=$root/build/webkit-probe
remote=/boot/home/webkit-probe.$$
cases=${*:-"target-info typecheck header batch flags cmake mixed"}
swiftc=${SWIFTC:-/boot/system/bin/swiftc}

rm -rf "$out"
mkdir -p "$out"

echo "== copy to $(PRINT_IP=1 "$ssh"):$remote"
trap '"$ssh" "rm -rf $remote" || echo "could not remove $remote from the VM" >&2' EXIT
"$ssh" "rm -rf $remote && mkdir -p $remote"
tar --no-xattrs -C "$here" --exclude run.sh -cf - . | "$ssh" "tar -C $remote -xf -"

fail=""
for c in $cases; do
	echo "== case $c"
	status=$("$ssh" "cd $remote && SWIFTC=$swiftc timeout -s KILL 1800 sh cases.sh $c > $c.log 2>&1; echo \$?") ||
		status="ssh failed"
	"$ssh" "cat $remote/$c.log" | tee "$out/$c.log"
	echo "exit status: $status"
	[ "$status" = 0 ] || fail="$fail $c"
done
if [ -z "$fail" ]; then echo "== RESULT: PASS"; else echo "== RESULT: FAIL:$fail"; exit 1; fi
