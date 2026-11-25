#!/bin/sh
# Prove the cross-built Swift compiler (scripts/build-swift-compiler-haiku.sh) and driver
# (scripts/build-swift-driver-haiku.sh) work natively on
# RenkuOS: copy the toolchain's bin/, lib/swift, lib/clang and include/swift (<swift/bridging>)
# with the sources here to a scratch
# directory on the RenkuOS-build VM, then, on the VM with that swiftc (cases.sh), compile, link and
# run:
#   version  swift-frontend and swiftc (swift-driver) --version, and their NEEDED/RUNPATH;
#   a        hello world;
#   b        tests/swift-hello/smoke.swift: generics, protocols, classes, enums, errors, strings,
#            Regex (without its --trap case);
#   c        import Dispatch: a DispatchGroup over a concurrent queue;
#   d        async/await: a TaskGroup that runs on more than one thread, an actor;
#   e        import Foundation: JSONEncoder, FileManager, Date().formatted();
#   f        a two-file module built with -emit-library into lib/libGreeter.so, and a program that
#            imports it and links it;
#   b-O, d-O b and d built with -O;
#   f-j4     f with -j4: the driver runs the per-file frontend jobs in parallel;
#   macro    the stdlib macro @DebugDescription (swift-syntax and the SwiftMacros plugin);
#   predicate  Foundation's #Predicate and #Expression (the FoundationMacros plugin of
#            scripts/build-foundation-macros-haiku.sh), with the plugin load and expansions shown;
#   modules  two modules in two swiftc invocations: a library with -emit-module, and a program that
#            finds it through -I and -L;
#   incr     a -j4 -incremental build of a three-file module, then a rebuild after touching one
#            file, which must recompile only that file;
#   cxx      C++ interop: import CxxStdlib, std::string and std::vector both ways, and a function of
#            a C++ header (cxx/Joined.h) through its module map, renamed with SWIFT_NAME from
#            <swift/bridging>, with no VFS overlay passed; the link must autolink swiftCxxStdlib.
# Every compile is single-job (the VM is shared) except f-j4's and incr's, and timed. A compile
# fails if swiftc falls back to the legacy driver. Prints each case's commands, swiftc -v output
# (jobs and link line) and exit status; exits 0 only if every case exits 0.
# Usage: run.sh [case...] (default: all of them).
# SWIFTC=<path on the VM> tests a swiftc already installed there instead (e.g. /boot/system/bin/swiftc
# from the swift_lang_bin package): no toolchain is copied, and the other tools come from the
# directory that swiftc resolves to.
# Needs: scripts/build-swift-compiler-haiku.sh and build-swift-driver-haiku.sh done, and the VM up
# (RenkuOS-on-Parallels/build-vm).
# Leaves nothing on the VM. The scratch directory there is per run, since the VM is shared.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
prefix=$root/build/haiku-arm64-toolchain/usr
out=$root/build/native-swift-tests
remote=/boot/home/native-swift-tests.$$
cases=${*:-"version a b b-O c d d-O e f f-j4 macro predicate modules incr cxx"}
swiftc=${SWIFTC:-}

if [ -z "$swiftc" ]; then
	[ -x "$prefix/bin/swift-frontend" ] ||
		{ echo "no $prefix/bin/swift-frontend: run scripts/build-swift-compiler-haiku.sh" >&2; exit 1; }
	[ -x "$prefix/bin/swift-driver" ] ||
		{ echo "no $prefix/bin/swift-driver: run scripts/build-swift-driver-haiku.sh" >&2; exit 1; }
fi
rm -rf "$out"
mkdir -p "$out"
cp -R "$here"/*.swift "$here/greeter" "$here/shapes" "$here/incremental" "$here/cxx" "$here/cases.sh" "$out/"
cp "$root/tests/swift-hello/smoke.swift" "$out/"

echo "== copy to $(PRINT_IP=1 "$ssh"):$remote"
trap '"$ssh" "rm -rf $remote" || echo "could not remove $remote from the VM" >&2' EXIT
"$ssh" "rm -rf $remote && mkdir -p $remote/toolchain"
# tar keeps swiftc, clang++ and ld.lld as the symlinks they are installed as, and --no-xattrs
# leaves out macOS metadata that Haiku's tar would warn about.
if [ -z "$swiftc" ]; then
	tar --no-xattrs -C "$prefix" -cf - bin lib/swift lib/clang include/swift include/module.modulemap |
		"$ssh" "tar -C $remote/toolchain -xf -"
	"$ssh" "du -sh $remote/toolchain"
fi
tar --no-xattrs -C "$out" -cf - . | "$ssh" "tar -C $remote -xf -"

fail=""
for c in $cases; do
	echo "== case $c"
	status=$("$ssh" "cd $remote && SWIFTC=$swiftc timeout -s KILL 1200 sh cases.sh $c > $c.log 2>&1; echo \$?") ||
		status="ssh failed"
	"$ssh" "cat $remote/$c.log"
	echo "exit status: $status"
	[ "$status" = 0 ] || fail="$fail $c"
done
if [ -z "$fail" ]; then echo "== RESULT: PASS"; else echo "== RESULT: FAIL:$fail"; exit 1; fi
