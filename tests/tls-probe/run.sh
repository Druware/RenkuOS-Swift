#!/bin/sh
# Cross-compile the TLS probes for aarch64-unknown-haiku with Xcode's clang, run them on the
# RenkuOS-build VM and print, per case, the build commands, TLS relocations, exit status and output.
# Needs: sysroot/haiku-arm64 (scripts/extract-sysroot.sh), build/host-llvm (scripts/build-host-tools.sh)
# and the VM up (RenkuOS-on-Parallels/build-vm/vm-up.sh). Leaves nothing on the VM.
# HAIKU_TLS=native links with lld's default layout instead (scripts/haiku-arm64-flags.sh).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
bin=$root/build/host-llvm/bin
out=$root/build/tls-probe
remote=/boot/home/tls-probe
cases="hello tls_exe tls_lib tls_lib_emutls"

sysroot=$root/sysroot/haiku-arm64
cflags="-O1 -Wall"
# The layout flags (haiku_ldflags): lld's default four PT_LOADs, 64 KiB apart, leave more unused
# space between segments than an unfixed runtime_loader's map_image() accepts (B_BAD_DATA), so by
# default this gives GNU ld's layout of RX + RW; HAIKU_TLS=native keeps lld's default layout.
. "$root/scripts/haiku-arm64-flags.sh"
cflags="$cflags $haiku_ldflags"

cc() {
	echo "+ xcrun clang -target aarch64-unknown-haiku --sysroot=$sysroot --ld-path=$bin/ld.lld $cflags $*"
	# shellcheck disable=SC2086 # cflags holds several words
	xcrun clang -target aarch64-unknown-haiku --sysroot="$sysroot" --ld-path="$bin/ld.lld" $cflags "$@"
}

# lib_case <name> [flags]: libtlsprobe.so in <name>/lib, found at run time through the loader's default %A/lib.
lib_case() {
	name=$1
	shift
	mkdir -p "$out/$name/lib"
	cc "$@" -fPIC -shared "$here/tls_var.c" -o "$out/$name/lib/libtlsprobe.so"
	cc "$@" "$here/tls_main.c" -L"$out/$name/lib" -ltlsprobe -o "$out/$name/$name"
}

rm -rf "$out"
mkdir -p "$out/hello" "$out/tls_exe"
echo "== build"
cc "$here/hello.c" -o "$out/hello/hello"
cc "$here/tls_main.c" "$here/tls_var.c" -o "$out/tls_exe/tls_exe"
lib_case tls_lib
lib_case tls_lib_emutls -femulated-tls

echo "== relocations"
for c in $cases; do
	for f in "$out/$c/$c" "$out/$c"/lib/*.so; do
		[ -f "$f" ] || continue
		echo "-- ${f#"$out"/}"
		"$bin/llvm-readelf" -r "$f" | grep -i tls || echo "(no TLS relocations)"
	done
done

echo "== run on $(PRINT_IP=1 "$ssh")"
"$ssh" "rm -rf $remote"
SCP=1 "$ssh" -q -r "$out" "vm:$remote"
for c in $cases; do
	echo "-- $c"
	"$ssh" "cd $remote/$c && ./$c > stdout 2> stderr; echo \"exit status: \$?\";
		echo '[stdout]'; cat stdout; echo '[stderr]'; cat stderr" || echo "(ssh failed: $?)"
done
"$ssh" "rm -rf $remote"
