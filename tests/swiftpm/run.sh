#!/bin/sh
## @file run.sh
## @brief Prove the cross-built SwiftPM (scripts/build-swiftpm-haiku.sh) works natively on RenkuOS.
##
## Copies the toolchain's bin/, lib/swift, lib/clang, include/swift, include/module.modulemap,
## share/pm, lib/libIndexStore.so* and lib/haiku-emutls-once.o with the packages here and the
## swift-syntax clone (Package.swift, Sources, Tests) to a per-run scratch directory on the VM, then
## runs each case there (cases.sh) with that toolchain's swift:
##   init       swift package init --type executable, swift build (the native build system, this
##              toolchain's swiftc and ManifestAPI), swift run, and swift run passing on the program's
##              exit status;
##   lib-test   swift package init --type library with XCTest, swift test with one passing test, then
##              with a failing one, which must be reported and make swift test exit 1;
##   local-dep  app/ depends on greeter/ with .package(path:);
##   c-target   cmix/: a C target with a public header (and a _Thread_local) used from Swift;
##   rebuild    after touching one of three files, swift build compiles only that file, and a second
##              build compiles nothing;
##   release    swift build -c release of a copy of cmix/;
##   macro      macro/: a macro target (CompilerPluginSupport) on the copied swift-syntax, expanded by
##              the plugin it builds;
##   offline    no case fetched anything: nothing in .build/repositories, checkouts or artifacts, only
##              local dependencies in workspace-state.json, no fetch messages in the logs; and a
##              control package with a remote dependency, whose fetch must be seen and fail.
## Every case runs with HOME, TMPDIR and the proxies pointed into the scratch directory and at a
## closed local port, so it can fetch nothing and write nothing outside the scratch directory, and
## fails on any warning, any "signal" exit report, or a fallback to the legacy driver. Prints each
## case's commands, output and exit status and keeps the logs in build/swiftpm-tests; exits 0 only if
## every case passes and nothing was written under /boot/home outside the scratch directory.
## Usage: run.sh [case...] (default: all of them, in the order above; offline checks the cases that
## ran before it in the same run).
## SWIFTC=<path on the VM> tests an installed toolchain instead (/boot/system/bin/swiftc from the
## swift_lang_bin package): nothing is copied but the packages, and swift is run from that directory.
## Needs: scripts/build-swiftpm-haiku.sh and build-xctest-haiku.sh done, and the VM up
## (VM=RenkuOS-swift-test for that one).
## Leaves nothing on the VM.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
prefix=$root/build/haiku-arm64-toolchain/usr
out=$root/build/swiftpm-tests
remote=/boot/home/swiftpm-tests.$$
cases=${*:-"init lib-test local-dep c-target rebuild release macro offline"}
swiftc=${SWIFTC:-}
# macOS tar would add AppleDouble ._ files, which SwiftPM takes for sources.
export COPYFILE_DISABLE=1

if [ -z "$swiftc" ]; then
	[ -x "$prefix/bin/swift-package" ] ||
		{ echo "no $prefix/bin/swift-package: run scripts/build-swiftpm-haiku.sh" >&2; exit 1; }
fi
rm -rf "$out"
mkdir -p "$out"

echo "== copy to $(PRINT_IP=1 "$ssh"):$remote"
trap '"$ssh" "rm -rf $remote" || echo "could not remove $remote from the VM" >&2' EXIT
# marker: what is newer than it under /boot/home, outside $remote, was written by this run.
"$ssh" "rm -rf $remote && mkdir -p $remote/toolchain && touch $remote/marker"
# tar keeps the symlinks (swiftc, swift-build, ...) as they are installed, and --no-xattrs leaves
# out macOS metadata that Haiku's tar would warn about.
if [ -z "$swiftc" ]; then
	tar --no-xattrs -C "$prefix" -cf - bin lib/swift lib/clang include/swift include/module.modulemap \
		share/pm lib/libIndexStore.so lib/libIndexStore.so.21.1 lib/haiku-emutls-once.o |
		"$ssh" "tar -C $remote/toolchain -xf -"
	"$ssh" "du -sh $remote/toolchain"
fi
# -m: the sources get the VM's clock, which may be behind this Mac's, so that rebuild's touch is newer.
tar --no-xattrs -C "$here" -cf - cases.sh greeter app cmix macro | "$ssh" "tar -C $remote -mxf -"
"$ssh" "mkdir $remote/swift-syntax"
tar --no-xattrs -C "$root/swift-syntax" -cf - Package.swift Sources Tests |
	"$ssh" "tar -C $remote/swift-syntax -mxf -"

fail=""
for c in $cases; do
	echo "== case $c"
	status=$("$ssh" "cd $remote && SWIFTC=$swiftc timeout -s KILL 3600 sh cases.sh $c > $c.log 2>&1; echo \$?") ||
		status="ssh failed"
	"$ssh" "cat $remote/$c.log" > "$out/$c.log"
	cat "$out/$c.log"
	echo "exit status: $status"
	[ "$status" = 0 ] || fail="$fail $c"
done

echo "== files written under /boot/home outside $remote"
"$ssh" "find /boot/home -newer $remote/marker ! -path /boot/home ! -path '$remote' ! -path '$remote/*'" \
	> "$out/leftovers.txt"
cat "$out/leftovers.txt"
[ ! -s "$out/leftovers.txt" ] || fail="$fail leftovers"
echo "logs: $out/*.log"
if [ -z "$fail" ]; then echo "== RESULT: PASS"; else echo "== RESULT: FAIL:$fail"; exit 1; fi
