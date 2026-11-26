#!/bin/sh
# Cross-compile gui-hello.swift, a Be API "Hello, World!" window driven from Swift through C++
# interop (Hello.h, linked with -lbe), with scripts/swiftc-haiku.sh, copy it with the SDK libraries
# in lib/ to the VM, start it in the VM's desktop session, take a screenshot there and copy it back
# to build/gui-hello/gui-hello.png, then quit the app.
# Usage: run.sh. Exits 0 if a non-empty screenshot came back and the app was running and quit on
# `hey quit`; look at the PNG to see the window.
# Needs: scripts/build-stdlib-haiku.sh done, and the VM up with its desktop running
# (RenkuOS-on-Parallels/build-vm/vm-up.sh).
# Leaves nothing on the VM.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
. "$root/scripts/haiku-arm64-flags.sh"
ssh=${HAIKU_SSH:+$root/scripts/ssh-host.sh}
ssh=${ssh:-$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh}
sdk=$root/build/haiku-$haiku_arch$haiku_variant-sdk/usr
out=$root/build/gui-hello$haiku_variant
remote=${HAIKU_REMOTE:-/boot/home}/gui-hello
signature=application/x-vnd.renkuos-swift-gui-hello

rm -rf "$out"
mkdir -p "$out/app/lib"
echo "== build"
"$root/scripts/swiftc-haiku.sh" -cxx-interoperability-mode=default -I "$here" \
	"$here/gui-hello.swift" -lbe -o "$out/app/gui-hello"
cp "$sdk"/lib/swift/haiku/*.so "$out/app/lib/"

echo "== run on $(PRINT_IP=1 "$ssh")"
"$ssh" "rm -rf $remote"
SCP=1 "$ssh" -q -r "$out/app" "vm:$remote"
# screenshot -s exits 112 even when it saved the file, hence the test -s.
"$ssh" "cd $remote && (./gui-hello > stdout 2> stderr &) && sleep 3 && { screenshot -s $remote/shot.png; test -s $remote/shot.png; }"
SCP=1 "$ssh" -q "vm:$remote/shot.png" "$out/gui-hello.png"
fail=0
"$ssh" "hey -s $signature quit" || fail=1
sleep 1
# Haiku's ps prints whole command lines, so anchor the match to skip grep itself.
"$ssh" "echo '[stdout]'; cat $remote/stdout; echo '[stderr]'; cat $remote/stderr; ! ps | grep -q '^\./gui-hello ' || { echo still running; kill gui-hello; exit 1; }" || fail=1
"$ssh" "rm -rf $remote"
[ -s "$out/gui-hello.png" ] || fail=1
echo "== screenshot: $out/gui-hello.png"
if [ "$fail" -eq 0 ]; then echo "== RESULT: PASS"; else echo "== RESULT: FAIL"; fi
exit "$fail"
