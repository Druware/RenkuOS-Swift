#!/bin/sh
# Cross-build bench_swift.swift against one of the two Swift SDKs, with the SDK's libraries, into
# build/dispatch-perf/<name>/{bin,lib} for run-vm.sh. Usage: build-swift.sh <name> emu|native
#   emu:    build/haiku-arm64-sdk (emulated TLS; runs on today's RenkuOS)
#   native: build/haiku-arm64-nativetls-sdk (HAIKU_TLS=native, scripts/haiku-arm64-flags.sh);
#           needs the runtime_loader from RenkuOS Source branch arm64/loader-tlsdesc
# Run it with run-vm.sh <name> bench_swift [current_task|tasklocal_get|task_hop...].
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
name=${1:?usage: build-swift.sh <name> emu|native}
case ${2:-} in
emu) HAIKU_TLS= ;;
native) HAIKU_TLS=native ;;
*) echo "tls mode must be emu or native" >&2; exit 1 ;;
esac
export HAIKU_TLS
. "$root/scripts/haiku-arm64-flags.sh"
out=$root/build/dispatch-perf/$name
rm -rf "$out"
mkdir -p "$out/bin" "$out/lib"
"$root/scripts/swiftc-haiku.sh" -O -parse-as-library "$here/bench_swift.swift" -o "$out/bin/bench_swift"
cp "$root"/build/haiku-arm64$haiku_variant-sdk/usr/lib/swift/haiku/*.so "$out/lib/"
echo "built $out"
