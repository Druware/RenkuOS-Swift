#!/bin/sh
# Build the RenkuOS arm64 Swift SDK (build/haiku-arm64-sdk/usr) from scratch, running the build
# scripts in order and stopping at the first one that fails. libdispatch runs twice: first for
# its C libraries, which the stdlib links, then for the Dispatch overlay and the install (see
# build-libdispatch-haiku.sh). Each script reuses what an earlier run left in build/.
# The scripts run through sh, so a missing executable bit does not matter.
# Needs: the clones patched (scripts/apply-patches.sh) and whatever each script's header lists.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)

for s in build-host-tools extract-sysroot build-libdispatch-haiku build-stdlib-haiku \
	build-libdispatch-haiku build-foundation-haiku build-corelibs-foundation-haiku build-xctest-haiku; do
	echo "==== $s.sh ($(date +%T))"
	sh "$root/scripts/$s.sh"
done
echo "==== build-all.sh: done ($(date +%T))"
