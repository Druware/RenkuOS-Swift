#!/bin/sh
# Make sysroot/haiku-arm64/ (a Haiku-layout sysroot for aarch64-unknown-haiku) from the
# Docker image renkuos-cross-compiler:arm64-master-native, plus a few hpkgs from the local arm64
# package repo (../build-arm64/build-vm/repo/packages) unpacked with the image's package tool.
# The sysroot lives on a case-sensitive APFS sparse image, sysroot.sparseimage, mounted at
# sysroot/haiku-arm64: Haiku's os/support/String.h and os/locale/Locale.h must not shadow
# <string.h> and <locale.h>, which they do on the Mac's case-insensitive disk.
# Needs: Docker Desktop (started here if it is not running), that image and that repo. Re-running
# replaces the sysroot with a fresh copy, then the build scripts can run again in their usual
# order (see build-all.sh). After a reboot only the attach is needed:
#   hdiutil attach -nobrowse -mountpoint sysroot/haiku-arm64 sysroot.sparseimage
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
image=renkuos-cross-compiler:arm64-master-native
img=$root/sysroot.sparseimage
out=$root/sysroot/haiku-arm64
gccdir=boot/system/develop/tools/lib/gcc/aarch64-unknown-haiku/13.3.0

if ! docker info >/dev/null 2>&1; then
	open -a Docker
	i=0
	until docker info >/dev/null 2>&1; do
		i=$((i + 1))
		[ "$i" -le 90 ] || { echo "Docker did not start" >&2; exit 1; }
		sleep 2
	done
fi

c=$(docker create "$image")
trap 'docker rm "$c" >/dev/null' EXIT

# Start from an empty image each time: detach and delete the old one, or the plain directory
# an earlier version of this script made.
if mount | grep -q " on $out "; then
	diskutil eject "$out" >/dev/null ||
		{ echo "cannot eject $out; see who holds it with: lsof +f -- $out" >&2; exit 1; }
fi
rm -rf "$out" "$img"
mkdir -p "$out"
hdiutil create -quiet -type SPARSE -fs "Case-sensitive APFS" -volname haiku-arm64 -size 4g "$img"
hdiutil attach -quiet -nobrowse -mountpoint "$out" "$img"

mkdir -p "$out/boot"
# The image's sysroot (/tools/cross-tools-arm64/sysroot) is only boot/system -> /system.
# docker cp refuses /system's relative symlinks that point above it, tar keeps them as they are.
docker export "$c" | tar -xf - -C "$out/boot" system
mkdir -p "$out/$gccdir"
# gcc's own crtbegin/crtend and libgcc live with the cross gcc, outside the sysroot. They go where
# a native Haiku gcc keeps them, which is where clang's Haiku driver looks for a GCC installation.
for f in crtbegin.o crtbeginS.o crtend.o crtendS.o libgcc.a libgcov.a; do
	docker cp "$c:/tools/cross-tools-arm64/lib/gcc/aarch64-unknown-haiku/13.3.0/$f" "$out/$gccdir/$f"
done
# Haiku keeps libstdc++'s headers in develop/headers/c++, where only Haiku's own gcc looks.
# clang finds them through the GCC installation's version-specific include/c++ directory.
mkdir -p "$out/$gccdir/include"
ln -s ../../../../../../headers/c++ "$out/$gccdir/include/c++"
# libexecinfo is not in the image's seed set, but Swift's Glibc module links it on Haiku and
# RenkuOS installs it. libxml2 and curl (with the libraries they need at link time: libiconv;
# nghttp2, libssh2, openssl3, libpsl, libidn, libintl, libunistring) are for swift-corelibs-
# foundation's FoundationXML and FoundationNetworking. Unpacked in the container's /tmp first so
# the image's /system/.PackageInfo is kept, then sent out as a tar on stdout: a bind mount of a
# path inside the sparse image would leave Docker Desktop's VM holding the volume, and the next
# run's eject would fail. The tar is staged on the normal disk under build/.
pkgs=$(cd "$root/../build-arm64/build-vm/repo/packages" && pwd)
tarball=$root/build/sysroot-hpkgs.tar
mkdir -p "$root/build"
docker run --rm -v "$pkgs:/pkgs:ro" "$image" sh -ec '
	mkdir /tmp/x
	for p in libexecinfo-1.1-6-arm64 libexecinfo_devel-1.1-6-arm64 \
		libxml2-2.15.3-1-arm64 libxml2_devel-2.15.3-1-arm64 \
		libiconv-1.18-1-arm64 libiconv_devel-1.18-1-arm64 \
		curl-8.23.0-1-arm64 curl_devel-8.23.0-1-arm64 \
		nghttp2-1.63.0-1-arm64 libssh2-1.11.1-1-arm64 openssl3-3.5.9-1-arm64 \
		libpsl-0.21.5-1-arm64 libidn-1.38-1-arm64 gettext_libintl-1.0-1-arm64 \
		libunistring-1.3-1-arm64; do
		package extract -C /tmp/x /pkgs/$p.hpkg >&2
	done
	rm /tmp/x/.PackageInfo
	tar -cf - -C /tmp/x .' > "$tarball"
tar -xf "$tarball" -C "$out/boot/system"
rm "$tarball"
# build-stdlib-haiku.sh links the SDK's swiftrt.o into the sysroot (see the shortcut there). On a
# re-run that link is restored here, since build-libdispatch-haiku.sh runs before the stdlib
# script and already links the Dispatch overlay when a stdlib exists.
rt=$root/build/haiku-arm64-sdk/usr/lib/swift/haiku/aarch64/swiftrt.o
if [ -f "$rt" ]; then
	mkdir -p "$out/usr/lib/swift/haiku/aarch64"
	ln -sf "$rt" "$out/usr/lib/swift/haiku/aarch64/swiftrt.o"
fi
du -sh "$out"
