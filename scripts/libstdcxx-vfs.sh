# Sourced by build-stdlib-haiku.sh and build-swift-compiler-haiku.sh, which set root and sysroot.
# shortcut: C++ interop imports libstdc++ as the clang module std, and libstdc++ needs a module
# map for that, or its headers are pulled textually into each clang module that includes them and
# clash ("'std::align' has different definitions in different modules"). Xcode's swift-frontend
# injects one only for Linux (getLibStdCxxFileMapping in lib/ClangImporter/ClangIncludePaths.cpp).
# This clang VFS overlay does what that function does: libstdcxx.modulemap with the libstdc++
# headers from the function's list that exist filled in at its "/// additional headers" line, and
# libstdcxx.h, both mapped into the libstdc++ include directory clang finds. Clang's module hash
# leaves out VFS overlays, so a module cache shared with compiles without it can serve a std
# module built without it; whoever adds it uses a private cache. Drop it once the Swift compiler
# on this Mac is one built from swift/, whose patch injects it for Haiku.
# libstdcxx_vfs <dir with libstdcxx.modulemap and libstdcxx.h> <output dir>: writes
# libstdcxx.modulemap and libstdcxx-vfs.yaml to the output dir.
libstdcxx_vfs() {
	cxx_dir=$(xcrun clang++ --target=$haiku_cpu-unknown-haiku --sysroot="$sysroot" -E -x c++ -v - \
		< /dev/null 2>&1 | awk '/^ .*\/include\/c\+\+$/ { print substr($0, 2); exit }')
	[ -d "$cxx_dir" ] || { echo "no libstdc++ include directory found" >&2; exit 1; }
	map=$1/libstdcxx.modulemap
	grep -q '/// additional headers' "$map" || { echo "no injection point in $map" >&2; exit 1; }
	mkdir -p "$2"
	{
		sed '/\/\/\/ additional headers/,$d' "$map"
		sed -n '/additionalFiles\[\] = {/,/};/p' "$root/swift/lib/ClangImporter/ClangIncludePaths.cpp" |
			grep -o '"[^"]*"' | tr -d '"' | while read -r h; do
				[ ! -e "$cxx_dir/$h" ] || printf '  header "%s"\n' "$h"
			done
		sed -n '/\/\/\/ additional headers/,$p' "$map"
	} > "$2/libstdcxx.modulemap"
	cat > "$2/libstdcxx-vfs.yaml" <<-EOF
	{ "version": 0, "roots": [ { "name": "$cxx_dir", "type": "directory", "contents": [
	  { "name": "module.modulemap", "type": "file", "external-contents": "$2/libstdcxx.modulemap" },
	  { "name": "libstdcxx.h", "type": "file", "external-contents": "$1/libstdcxx.h" } ] } ] }
	EOF
}
