#!/bin/sh
# Make sysroot/haiku-x86_64/ (a Haiku-layout sysroot for x86_64-unknown-haiku, the counterpart
# of extract-sysroot.sh's arm64 one) by copying an installed x86_64 RenkuOS over ssh: the headers
# and libraries (develop/headers, develop/lib, lib) and gcc's own directory (crt*.o, libgcc,
# libstdc++'s headers in include/c++, where clang's Haiku driver looks), without gcc's programs.
# Like the arm64 one it lives on a case-sensitive APFS sparse image, sysroot-x86_64.sparseimage,
# mounted at sysroot/haiku-x86_64 (see extract-sysroot.sh for why).
# Usage: HAIKU_SSH=<ssh host> extract-sysroot-x86_64.sh. Needs that host to have the develop
# packages the SDK links against installed; nothing is written there.
# Re-running replaces the sysroot. After a reboot only the attach is needed:
#   hdiutil attach -nobrowse -mountpoint sysroot/haiku-x86_64 sysroot-x86_64.sparseimage
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
host=${HAIKU_SSH:?HAIKU_SSH is not set}
img=$root/sysroot-x86_64.sparseimage
out=$root/sysroot/haiku-x86_64
gccdir=system/develop/tools/lib/gcc/x86_64-unknown-haiku/15.3.0

if mount | grep -q " on $out "; then
	diskutil eject "$out" >/dev/null ||
		{ echo "cannot eject $out; see who holds it with: lsof +f -- $out" >&2; exit 1; }
fi
rm -rf "$out" "$img"
mkdir -p "$out"
hdiutil create -quiet -type SPARSE -fs "Case-sensitive APFS" -volname haiku-x86_64 -size 4g "$img"
hdiutil attach -quiet -nobrowse -mountpoint "$out" "$img"
mkdir -p "$out/boot"
# shellcheck disable=SC2029 # gccdir is expanded here on purpose
ssh "$host" "cd /boot && tar -cf - --exclude='cc1*' --exclude=lto1 --exclude=lto-wrapper \
	--exclude=collect2 --exclude=plugin --exclude=g++-mapper-server --exclude=install-tools \
	system/develop/headers system/develop/lib system/lib $gccdir" | tar -xf - -C "$out/boot"
# build-stdlib-haiku.sh links the SDK's swiftrt.o into the sysroot; restore it on a re-run.
rt=$root/build/haiku-x86_64-sdk/usr/lib/swift/haiku/x86_64/swiftrt.o
if [ -f "$rt" ]; then
	mkdir -p "$out/usr/lib/swift/haiku/x86_64"
	ln -sf "$rt" "$out/usr/lib/swift/haiku/x86_64/swiftrt.o"
fi
du -sh "$out"
