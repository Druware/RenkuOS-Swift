# Sourced by build-stdlib-haiku.sh and swiftc-haiku.sh: the flags every aarch64-unknown-haiku
# compile and link needs until RenkuOS's runtime_loader is fixed (another session works on it).
# HAIKU_TLS=native opts in to native TLS and lld's default layout, for a runtime_loader with
# RenkuOS branch arm64/loader-tlsdesc. haiku_variant then names separate build trees and SDK
# (build/<tree>-nativetls, build/haiku-arm64-nativetls-sdk); it is empty by default. Only the
# SDK scripts and test runners that use haiku_variant accept it; the toolchain scripts refuse.
# The flags are explicit both ways because patches/llvm-project.patch makes our clang default to
# emulated TLS and GNU ld's layout on aarch64 Haiku (Xcode's clang does neither).
if [ "${HAIKU_TLS:-}" = native ]; then
	case $(basename "$0") in
	build-libdispatch-haiku.sh | build-stdlib-haiku.sh | build-foundation-haiku.sh | \
		build-corelibs-foundation-haiku.sh | build-xctest-haiku.sh | swiftc-haiku.sh | run.sh | \
		build-swift.sh) ;;
	*) echo "HAIKU_TLS=native: $0 has no native-TLS variant" >&2; exit 1 ;;
	esac
	haiku_tls=-fno-emulated-tls
	haiku_ldflags=-Wl,--rosegment,-z,relro
	haiku_variant=-nativetls
else
	# shortcut: runtime_loader rejects R_AARCH64_TLSDESC, which clang emits for all dynamic TLS
	# on AArch64, so C and C++ use emulated TLS, and Swift too through -Xcc (IRGen copies
	# clang's EmulatedTLS setting). Make HAIKU_TLS=native the default once the loader that
	# applies TLSDESC relocations (arm64/loader-tlsdesc) ships in the OS release.
	haiku_tls=-femulated-tls
	# shortcut: runtime_loader rejects lld's default four PT_LOADs; this gives GNU ld's RX + RW
	# layout. Goes with the above: the same branch maps lld's default layout.
	haiku_ldflags=-Wl,--no-rosegment,-z,norelro
	haiku_variant=
fi
