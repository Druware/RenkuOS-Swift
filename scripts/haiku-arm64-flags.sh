# Sourced by build-stdlib-haiku.sh and swiftc-haiku.sh: the flags every aarch64-unknown-haiku
# compile and link needs until RenkuOS's runtime_loader is fixed (another session works on it).
# HAIKU_TLS=native opts in to native TLS and lld's default layout, for a runtime_loader with
# RenkuOS branch arm64/loader-tlsdesc. haiku_variant then names separate build trees and SDK
# (build/<tree>-nativetls, build/haiku-arm64-nativetls-sdk); it is empty by default. Only the
# SDK scripts and test runners that use haiku_variant accept it; the toolchain scripts refuse.
# The flags are explicit both ways because patches/llvm-project.patch makes our clang default to
# emulated TLS and GNU ld's layout on aarch64 Haiku (Xcode's clang does neither).
# HAIKU_ARCH=x86_64 targets x86_64-unknown-haiku instead of the default arm64: haiku_arch names
# the sysroot, build trees and SDK (sysroot/haiku-x86_64, build/haiku-x86_64-sdk), haiku_cpu is
# the triple's CPU, haiku_tls_relocs matches the TLS relocations runtime_loader cannot apply
# (TLSDESC on arm64; the test runners check for them). Only the SDK scripts and test runners
# accept it, as for HAIKU_TLS.
haiku_arch=${HAIKU_ARCH:-arm64}
case $haiku_arch in
arm64) haiku_cpu=aarch64 haiku_tls_relocs=R_AARCH64_TLS haiku_sysroot_image=sysroot.sparseimage ;;
x86_64)
	case $(basename "$0") in
	build-libdispatch-haiku.sh | build-stdlib-haiku.sh | build-foundation-haiku.sh | \
		build-corelibs-foundation-haiku.sh | swiftc-haiku.sh | run.sh) ;;
	*) echo "HAIKU_ARCH=x86_64: $0 has no x86_64 variant" >&2; exit 1 ;;
	esac
	# shortcut: the same emulated TLS and GNU ld layout as arm64, not verified to be needed on
	# x86_64 (whose dynamic TLS is not TLSDESC), so any TLS relocation is flagged as on arm64.
	haiku_cpu=x86_64 haiku_tls_relocs='R_X86_64_(DTP|TP)' haiku_sysroot_image=sysroot-x86_64.sparseimage ;;
*) echo "HAIKU_ARCH=$haiku_arch: not arm64 or x86_64" >&2; exit 1 ;;
esac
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
