# Sourced by build-stdlib-haiku.sh and swiftc-haiku.sh: the flags every aarch64-unknown-haiku
# compile and link needs until RenkuOS's runtime_loader is fixed (another session works on it).
# shortcut: runtime_loader rejects R_AARCH64_TLSDESC, which clang emits for all dynamic TLS on
# AArch64, so C and C++ use emulated TLS, and Swift too through -Xcc (IRGen copies clang's
# EmulatedTLS setting). Drop once the loader applies TLSDESC relocations.
haiku_tls=-femulated-tls
# shortcut: runtime_loader rejects lld's default four PT_LOADs; this gives GNU ld's RX + RW
# layout. Drop once the loader maps lld's default layout.
haiku_ldflags=-Wl,--no-rosegment,-z,norelro
