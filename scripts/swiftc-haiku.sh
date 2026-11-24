#!/bin/sh
# Compile and link Swift for aarch64-unknown-haiku (RenkuOS arm64) with Xcode's swiftc against
# the stdlib from scripts/build-stdlib-haiku.sh. Arguments go to swiftc, e.g.
#   scripts/swiftc-haiku.sh hello.swift -o hello
# The full command is printed to stderr. Programs find libswiftCore.so and friends at run time
# in lib/ next to the executable (runtime_loader's default %A/lib), so copy them there.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
sdk=$root/build/haiku-arm64-sdk/usr
. "$root/scripts/haiku-arm64-flags.sh"
# shortcut: Xcode's swift-frontend imports _Concurrency implicitly only for Darwin, Windows and
# Linux (shouldImportConcurrencyByDefault in lib/Frontend/Frontend.cpp), so it is imported by
# -import-module (the last line below). Drop once the host compiler is one built from swift/
# with isOSHaiku() added there.
set -- -target aarch64-unknown-haiku -sdk "$root/sysroot/haiku-arm64" \
	-resource-dir "$sdk/lib/swift" -Xcc "$haiku_tls" \
	-use-ld="$root/build/host-llvm/bin/ld.lld" -Xclang-linker "$haiku_ldflags" \
	-tools-directory "$sdk/bin" -no-toolchain-stdlib-rpath \
	-Xcc -ivfsoverlay -Xcc "$sdk/lib/swift/haiku/aarch64/glibc-vfs.yaml" \
	-Xfrontend -import-module -Xfrontend _Concurrency "$@"
echo "+ xcrun swiftc $*" >&2
exec xcrun swiftc "$@"
