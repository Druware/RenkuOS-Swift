#!/bin/sh
# Build the host tools Xcode lacks, from the cloned sources, with Xcode's clang:
# ninja and cmake into build/host-tools/, then ld.lld, llvm-ar, llvm-ranlib, llvm-objcopy,
# llvm-strip and llvm-readelf into build/host-llvm/bin/, plus the host tools the cross build of
# llvm-project (build-llvm-haiku.sh) takes from there instead of building them natively:
# llvm-tblgen, llvm-min-tblgen, clang-tblgen, llvm-config and llvm-nm. Re-running skips
# finished steps.
# Needs: Xcode command line tools, python3, make, and at least 50 GiB free (uses about 1 GB).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tools=$root/build/host-tools
llvm=$root/build/host-llvm
jobs=$(sysctl -n hw.ncpu)
export CC="$(xcrun -f clang)" CXX="$(xcrun -f clang++)" SDKROOT="$(xcrun --show-sdk-path)"

df -h "$root"
free_gib=$(df -g "$root" | awk 'NR == 2 { print $4 }')
[ "$free_gib" -ge 50 ] || { echo "only $free_gib GiB free, need 50" >&2; exit 1; }

mkdir -p "$tools/bin"
if [ ! -x "$tools/bin/ninja" ]; then
	# configure.py writes its outputs into the current directory, so the clone stays clean.
	mkdir -p "$tools/ninja-build"
	(cd "$tools/ninja-build" && python3 "$root/ninja/configure.py" --bootstrap)
	cp "$tools/ninja-build/ninja" "$tools/bin/ninja"
fi

if [ ! -x "$tools/bin/cmake" ]; then
	mkdir -p "$tools/cmake-build"
	(cd "$tools/cmake-build" &&
		"$root/cmake/bootstrap" --prefix="$tools" --parallel="$jobs" -- -DCMAKE_BUILD_TYPE=Release &&
		make -j"$jobs" install)
fi

export PATH="$tools/bin:$PATH"
# Re-configures a tree from before clang-tblgen was added.
if ! grep -qx 'LLVM_ENABLE_PROJECTS:STRING=clang;lld' "$llvm/CMakeCache.txt" 2>/dev/null; then
	cmake -G Ninja -S "$root/llvm-project/llvm" -B "$llvm" \
		-DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX" \
		-DLLVM_ENABLE_ASSERTIONS=OFF \
		-DLLVM_ENABLE_PROJECTS="clang;lld" \
		-DLLVM_TARGETS_TO_BUILD="AArch64;X86" \
		-DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF \
		-DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF
fi
ninja -C "$llvm" lld llvm-ar llvm-ranlib llvm-objcopy llvm-strip llvm-readelf \
	llvm-tblgen llvm-min-tblgen clang-tblgen llvm-config llvm-nm
ls -l "$llvm/bin"
