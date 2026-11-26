#!/bin/sh
# Compile and link Swift for aarch64-unknown-haiku (RenkuOS arm64) with Xcode's swiftc against
# the stdlib from scripts/build-stdlib-haiku.sh. Arguments go to swiftc, e.g.
#   scripts/swiftc-haiku.sh hello.swift -o hello
# The full command is printed to stderr. `import Dispatch` needs no extra flags:
# scripts/build-libdispatch-haiku.sh installs the Dispatch module, its C module map and
# libdispatch.so, libBlocksRuntime.so and libswiftDispatch.so into -resource-dir, beside the
# stdlib, which swiftc searches for modules and libraries. scripts/build-foundation-haiku.sh does
# the same for Foundation, and installs its macro plugin (for #Predicate), which the
# -load-plugin-executable below runs on this Mac. Programs find all these libraries at run time
# in lib/ next to the executable (runtime_loader's default %A/lib), so copy them there.
# With C++ interop on (-cxx-interoperability-mode=, -enable-experimental-cxx-interop), C++
# headers can include <swift/bridging> and `import CxxStdlib` works; C++ code that includes a
# header from -emit-clang-header-path compiles with -I <SDK>/usr/lib/swift (for swiftToCxx/).
# Also the Swift compiler of the libdispatch and Foundation CMake builds, so it holds the Haiku
# Swift flags.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
. "$root/scripts/haiku-arm64-flags.sh"
sdk=$root/build/haiku-$haiku_arch$haiku_variant-sdk/usr
# shortcut: Xcode's swift-frontend imports _Concurrency implicitly only for Darwin, Windows and
# Linux (shouldImportConcurrencyByDefault in lib/Frontend/Frontend.cpp), so it is imported by
# -import-module (the last line below). Drop once the host compiler is one built from swift/
# with isOSHaiku() added there.
set -- -target $haiku_cpu-unknown-haiku -sdk "$root/sysroot/haiku-$haiku_arch" \
	-resource-dir "$sdk/lib/swift" -Xcc "$haiku_tls" \
	-use-ld="$root/build/host-llvm/bin/ld.lld" -Xclang-linker "$haiku_ldflags" \
	-tools-directory "$sdk/bin" -no-toolchain-stdlib-rpath \
	-load-plugin-executable "$sdk/lib/swift/host/plugins/FoundationMacros#FoundationMacros" \
	-Xcc -ivfsoverlay -Xcc "$sdk/lib/swift/haiku/$haiku_cpu/glibc-vfs.yaml" \
	-Xfrontend -import-module -Xfrontend _Concurrency "$@"
# shortcut: Xcode's swift-frontend injects the libstdc++ module map only for Linux (see
# libstdcxx-vfs.sh; build-stdlib-haiku.sh installs the overlay, used with its own module cache)
# and autolinks swiftCxxStdlib only for the platforms in registerCxxInteropLibraries
# (lib/AST/ModuleDependencies.cpp), so both are added here; <swift/bridging> is in the SDK's
# include directory. Drop the overlay, cache and -l once the host compiler is one built from
# swift/, whose patch does both for Haiku.
for a; do
	case $a in
	-cxx-interoperability-mode=off) ;;
	-cxx-interoperability-mode=* | -enable-experimental-cxx-interop)
		set -- -Xcc -ivfsoverlay -Xcc "$sdk/lib/swift/haiku/$haiku_cpu/libstdcxx-vfs.yaml" \
			-module-cache-path "$sdk/../module-cache" -Xcc -I"$sdk/include" -lswiftCxxStdlib "$@"
		break ;;
	esac
done
echo "+ xcrun swiftc $*" >&2
exec xcrun swiftc "$@"
