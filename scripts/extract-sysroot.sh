#!/bin/sh
# Make sysroot/haiku-arm64/ (a Haiku-layout sysroot for aarch64-unknown-haiku) from the
# Docker image renkuos-cross-compiler:arm64-master-native, without running the container.
# Needs: Docker Desktop (started here if it is not running) and that image. Re-running
# replaces the sysroot with a fresh copy.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
image=renkuos-cross-compiler:arm64-master-native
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

rm -rf "$out"
mkdir -p "$out/boot/system"
# The image's sysroot (/tools/cross-tools-arm64/sysroot) is only boot/system -> /system.
# Only develop/ (headers, crt*.o, libgcc.a, libstdc++ headers) and lib/ (libroot, libgcc_s,
# libstdc++, ...) are copied: the rest of /system has names that collide on a case-insensitive disk.
docker cp "$c:/system/develop" "$out/boot/system/develop"
docker cp "$c:/system/lib" "$out/boot/system/lib"
mkdir -p "$out/$gccdir"
# gcc's own crtbegin/crtend and libgcc live with the cross gcc, outside the sysroot. They go where
# a native Haiku gcc keeps them, which is where clang's Haiku driver looks for a GCC installation.
for f in crtbegin.o crtbeginS.o crtend.o crtendS.o libgcc.a libgcov.a; do
	docker cp "$c:/tools/cross-tools-arm64/lib/gcc/aarch64-unknown-haiku/13.3.0/$f" "$out/$gccdir/$f"
done
du -sh "$out"
