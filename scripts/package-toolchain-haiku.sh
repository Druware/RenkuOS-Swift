#!/bin/sh
# Package the RenkuOS-hosted Swift toolchain (build/haiku-arm64-toolchain/usr, see
# scripts/build-toolchain-all.sh) as build/swift-6.4.3-aarch64-unknown-haiku.tar.xz, the binary that
# the RenkuOSPorts recipe dev-lang/swift_lang_bin installs. The tarball has one top-level directory,
# swift-6.4.3-aarch64-unknown-haiku/, laid out as the toolchain is installed (relocatable: every
# tool finds the rest through its own path), with only what compiling, linking and running Swift
# and C/C++ on RenkuOS needs:
#   bin/          the Swift tools ($swift_bin, with SwiftPM's swift-package and its swift-build,
#                 swift-test, swift-run and swift-sdk names) and clang, clang++, clang-cpp, ld.lld
#                 and the LLVM binutils ($llvm_bin_keep), symlinks kept as symlinks;
#   lib/swift/    the SDK (lib/swift/haiku: stdlib, Dispatch, Foundation, swiftrt.o, the Cxx and
#                 CxxStdlib overlays with their static libswiftCxx.a and libswiftCxxStdlib.a), the
#                 C module maps and shims, apinotes/ and swiftToCxx/ for C++ interop, the host
#                 plugins and swift-syntax libraries (lib/swift/host), SwiftPM's manifest and
#                 plugin libraries (lib/swift/pm), XCTest (lib/swift/haiku);
#   lib/clang/21  clang's resource dir (lib/swift/clang points at it);
#   lib/haiku-emutls-once.o  for user C++ that uses std::call_once (see haiku-emutls-once.cpp);
#   lib/libIndexStore.so*  swift test's test discovery reads the index store through it;
#   include/swift <swift/bridging> (C++ annotations for Swift) and its module maps, with
#                 include/module.modulemap; swiftc does not search include/ itself (the recipe
#                 links include/swift into the system headers);
#   share/        features.json, compatibility symbols, the diagnostics' educational notes, and
#                 share/pm (SwiftPM's config.json and Swift Build's resources).
# Left out, needed only to rebuild the compiler or to build tools against LLVM: LLVM's and Clang's
# static .a libraries, lib/cmake, the rest of include/ (LLVM and Clang headers), local/include,
# the shared libLTO, libclang, libclang-cpp, libRemarks, libCASPluginTest and libswiftDemangle
# (nothing packaged NEEDs them), llvm-config and llvm-tblgen, the non-Haiku linker
# and driver names (lld-link, ld64.lld, wasm-ld, clang-cl, clang-cache), and the SDK's macOS
# FoundationMacros plugin (host/plugins/FoundationMacros, for cross builds on the Mac).
# Every ELF file is stripped with llvm-strip --strip-debug: the symbol tables stay (dynamic symbols,
# backtraces), only DWARF goes. The build's assertions are not touched.
# Checks, which fail the script: every listed tool is installed, the only static libraries are
# libswiftCxx.a and libswiftCxxStdlib.a, nothing in the package is Mach-O,
# and every NEEDED library that the package does not contain is in $system_libs, which the
# recipe's REQUIRES covers (change both together).
# Prints the uncompressed and compressed sizes and the SHA-256 (the recipe's CHECKSUM_SHA256).
# shortcut: a binary package of a toolchain cross-built on a Mac, as the user chose; replace with
# a recipe that builds the toolchain natively on RenkuOS once the toolchain can build itself.
# Needs: scripts/build-swift-driver-haiku.sh, build-xctest-haiku.sh and build-swiftpm-haiku.sh done
# (the whole toolchain installed), build/host-llvm (llvm-readelf, llvm-strip), xz, about 2 GiB free.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
prefix=$root/build/haiku-arm64-toolchain/usr
name=swift-6.4.3-aarch64-unknown-haiku
stage=$root/build/$name
tarball=$root/build/$name.tar.xz
llvm_bin=$root/build/host-llvm/bin

swift_bin="swift-frontend swift-driver swift swiftc swift-legacy-driver swiftc-legacy-driver
	swift-api-digester swift-autolink-extract swift-cache-tool swift-demangle swift-help
	swift-plugin-server swift-symbolgraph-extract swift-synthesize-interface
	swift-package swift-build swift-test swift-run swift-sdk"
llvm_bin_keep="clang-21 clang clang++ clang-cpp lld ld.lld llvm-ar llvm-ranlib llvm-nm llvm-objcopy
	llvm-strip llvm-objdump llvm-readobj llvm-readelf"
# NEEDED libraries the system provides, by package: haiku (libroot, libbsd, libnetwork),
# gcc_syslibs (libstdc++, libgcc_s), libexecinfo, zlib, zstd, ncurses6 (swift-driver's terminal
# output), libxml2 (FoundationXML), curl (FoundationNetworking).
system_libs="libroot.so libbsd.so libnetwork.so libstdc++.so.6 libgcc_s.so.1 libexecinfo.so.1.1
	libz.so.1 libzstd.so.1 libncursesw.so.6 libxml2.so.16 libcurl.so.4"

df -h "$root"
[ -x "$prefix/bin/swift-driver" ] ||
	{ echo "no $prefix/bin/swift-driver: run scripts/build-toolchain-all.sh first" >&2; exit 1; }

rm -rf "$stage" "$tarball"
mkdir -p "$stage/bin" "$stage/lib" "$stage/include"
# cp -RP copies the symlinks (swiftc -> swift-driver, clang++ -> clang, ...) as symlinks, and
# fails on a missing name.
(cd "$prefix/bin" && cp -RP $swift_bin $llvm_bin_keep "$stage/bin/")
(cd "$prefix/lib" && cp -RP swift clang haiku-emutls-once.o libIndexStore.so libIndexStore.so.21.1 "$stage/lib/")
(cd "$prefix/include" && cp -RP swift module.modulemap "$stage/include/")
cp -RP "$prefix/share" "$stage/"
rm -rf "$stage/lib/swift/host/plugins/FoundationMacros"
archives=$(cd "$stage" && find . -name '*.a' | sort | tr '\n' ' ')
[ "$archives" = "./lib/swift/haiku/libswiftCxx.a ./lib/swift/haiku/libswiftCxxStdlib.a " ] ||
	{ echo "static libraries in the package: $archives" >&2; exit 1; }

# Strip the ELF files and collect their NEEDED entries; refuse Mach-O.
needed=$stage.needed
: > "$needed"
find "$stage" -type f | while read -r f; do
	case $(od -An -tx1 -N4 "$f" | tr -d ' \n') in
	7f454c46)
		"$llvm_bin/llvm-strip" --strip-debug "$f"
		"$llvm_bin/llvm-readelf" -d "$f" | sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p' >> "$needed";;
	cffaedfe|cefaedfe|cafebabe)
		echo "Mach-O file in the package: $f" >&2; exit 1;;
	esac
done
external=$(sort -u "$needed" | while read -r lib; do
	[ -n "$(find "$stage" -name "$lib" -print -quit)" ] || echo "$lib"
done)
rm "$needed"
echo "== NEEDED libraries not in the package:" $external
for lib in $external; do
	case " $(echo $system_libs) " in
	*" $lib "*) ;;
	*) echo "unexpected NEEDED $lib: add its package to the recipe's REQUIRES and to system_libs" >&2
		exit 1;;
	esac
done

# --no-xattrs and COPYFILE_DISABLE leave out macOS metadata (no ._* files); owner root on Haiku.
COPYFILE_DISABLE=1 tar --no-xattrs --uid 0 --gid 0 --uname user --gname root \
	-C "$root/build" -cf - "$name" | xz -T0 -9 > "$tarball.part"
mv "$tarball.part" "$tarball"

echo "== $tarball"
echo "uncompressed: $(du -shA "$stage" | cut -f1) ($(du -sk "$stage" | cut -f1) KiB on disk)"
echo "compressed: $(du -shA "$tarball" | cut -f1) ($(wc -c < "$tarball" | tr -d ' ') bytes)"
echo "sha256: $(shasum -a 256 "$tarball" | cut -d' ' -f1)"
rm -rf "$stage"
