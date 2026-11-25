#!/bin/sh
# Cross-build an experimental libdispatch (C library and BlocksRuntime only, no Swift overlay)
# plus the dispatch-perf benchmarks for aarch64-unknown-haiku, into build/dispatch-perf/<name>.
# Usage: build.sh <name> <libdispatch source dir> emu|native|emu-lldlayout
#   emu:    -femulated-tls and the GNU-ld-like layout flags, as scripts/haiku-arm64-flags.sh
#           (runs on today's RenkuOS)
#   native: native TLS (TLSDESC) and lld's default layout; needs the runtime_loader from
#           RenkuOS Source branch arm64/loader-tlsdesc
# EXTRA_CFLAGS and EXTRA_LDFLAGS are added to the libdispatch build, e.g. for the perf counters:
#   EXTRA_CFLAGS=-DDISPATCH_PERF_COUNTERS=1 EXTRA_LDFLAGS=-Wl,--wrap=__emutls_get_address
# Never touches the SDK or build/libdispatch-haiku-arm64. Same CMake setup as
# scripts/build-libdispatch-haiku.sh. Result: build/dispatch-perf/<name>/{lib,bin}.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
name=$1; src=$(cd "$2" && pwd); tls=$3
sysroot=$root/sysroot/haiku-arm64
llvm_bin=$root/build/host-llvm/bin
out=$root/build/dispatch-perf/$name
export PATH="$root/build/host-tools/bin:$llvm_bin:$PATH"

mount | grep -q " on $sysroot " || { echo "sysroot not mounted: $sysroot" >&2; exit 1; }
. "$root/scripts/haiku-arm64-flags.sh"
case $tls in
emu) ;;
native) haiku_tls=; haiku_ldflags= ;;
emu-lldlayout) haiku_ldflags= ;; # emulated TLS with lld's default layout: tells the two apart
*) echo "tls mode must be emu, native or emu-lldlayout" >&2; exit 1 ;;
esac

# the stdatomic.h workaround from build-libdispatch-haiku.sh
fix=$out/include-fix
mkdir -p "$fix" "$out/lib" "$out/bin"
cat > "$fix/stdatomic.h" <<-'EOF'
	#pragma push_macro("__STDC_HOSTED__")
	#undef __STDC_HOSTED__
	#define __STDC_HOSTED__ 0
	#include_next <stdatomic.h>
	#pragma pop_macro("__STDC_HOSTED__")
	EOF
cflags="$haiku_tls -isystem $fix ${EXTRA_CFLAGS:-}"
cmake -G Ninja -S "$src" -B "$out/build" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_SYSTEM_NAME=Haiku -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
	-DCMAKE_SYSROOT="$sysroot" \
	-DCMAKE_C_COMPILER="$(xcrun -f clang)" -DCMAKE_CXX_COMPILER="$(xcrun -f clang++)" \
	-DCMAKE_C_COMPILER_TARGET=aarch64-unknown-haiku -DCMAKE_CXX_COMPILER_TARGET=aarch64-unknown-haiku \
	-DCMAKE_AR="$llvm_bin/llvm-ar" -DCMAKE_RANLIB="$llvm_bin/llvm-ranlib" \
	-DCMAKE_C_FLAGS="$cflags" -DCMAKE_CXX_FLAGS="$cflags" \
	-DCMAKE_LINKER_TYPE=HAIKU \
	-DCMAKE_C_USING_LINKER_HAIKU="--ld-path=$llvm_bin/ld.lld $haiku_ldflags ${EXTRA_LDFLAGS:-}" \
	-DCMAKE_CXX_USING_LINKER_HAIKU="--ld-path=$llvm_bin/ld.lld $haiku_ldflags ${EXTRA_LDFLAGS:-}" \
	-DENABLE_SWIFT=NO -DBUILD_TESTING=NO -DENABLE_DTRACE=NO > "$out/cmake.log"
ninja -C "$out/build" dispatch BlocksRuntime > "$out/ninja.log"
cp "$out/build/libdispatch.so" "$out/build/libBlocksRuntime.so" "$out/lib/"

cc() {
	# shellcheck disable=SC2086 # haiku_tls and haiku_ldflags hold zero or more words
	xcrun clang -target aarch64-unknown-haiku --sysroot="$sysroot" --ld-path="$llvm_bin/ld.lld" \
		-O2 -Wall -isystem "$fix" $haiku_tls $haiku_ldflags "$@"
}
cc -fblocks -I"$src" -I"$src/src/BlocksRuntime" "$here/bench_dispatch.c" \
	-L"$out/lib" -ldispatch -lBlocksRuntime -lm -o "$out/bin/bench_dispatch"
# prim_tls's two libraries: one variable each, emulated and (native builds only) TLSDESC
cc -fPIC -shared -femulated-tls -DTLS_NAME=tls_emu "$here/tls_lib.c" -o "$out/lib/libtls_emu.so"
prim_defs=
if [ "$tls" = native ]; then
	cc -fPIC -shared -DTLS_NAME=tls_native "$here/tls_lib.c" -o "$out/lib/libtls_native.so"
	prim_defs="-DHAVE_TLS_NATIVE -ltls_native"
fi
# shellcheck disable=SC2086
cc "$here/bench_prim.c" -L"$out/lib" -ltls_emu $prim_defs -lgnu -o "$out/bin/bench_prim"
# the same benchmarks with libroot's malloc serialized under a spin lock (malloc_spin.c);
# libmallocspin comes first in DT_NEEDED so its malloc() wins symbol lookup
cc -fPIC -shared "$here/malloc_spin.c" -o "$out/lib/libmallocspin.so"
cc -fblocks -I"$src" -I"$src/src/BlocksRuntime" "$here/bench_dispatch.c" \
	-L"$out/lib" -lmallocspin -ldispatch -lBlocksRuntime -lm -o "$out/bin/bench_dispatch_ms"
# shellcheck disable=SC2086
cc "$here/bench_prim.c" -L"$out/lib" -lmallocspin -ltls_emu $prim_defs -lgnu -o "$out/bin/bench_prim_ms"
# libroot's heap mutexes: spin policies (lockbench.c) and cross-thread malloc (malloc_stress.c)
cc "$here/lockbench.c" -o "$out/bin/lockbench"
cc "$here/malloc_stress.c" -o "$out/bin/malloc_stress"
echo "built $out"
