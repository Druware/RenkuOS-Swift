#!/bin/sh
# Run a dispatch-perf build (tests/dispatch-perf/build.sh <name> ...) on the shared RenkuOS-build
# VM. Usage: run-vm.sh <name> <bench_dispatch|bench_prim|profile...> [args...]
#   run-vm.sh emu bench_dispatch group_notify     runs one benchmark
#   run-vm.sh emu profile -S bench_dispatch ...   runs Haiku's profile(1) on it
# Prints the VM's load before running and refuses to time anything if the 1-minute load is
# 0.5 or more (FORCE=1 overrides). Copies the build to /boot/home/dispatch-perf-<name> and
# removes it afterwards. Only emulated-TLS builds load on today's RenkuOS.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
name=$1; shift
dir=$root/build/dispatch-perf/$name
remote=/boot/home/dispatch-perf-$name-$$
[ -d "$dir/bin" ] || { echo "no build in $dir" >&2; exit 1; }
# ssh to the VM sometimes times out connecting; retry the idempotent steps
retry() { "$@" || { sleep 5; "$@"; } || { sleep 15; "$@"; }; }

# wait up to 5 minutes for the VM to be idle
tries=0
while :; do
	up=$(retry "$ssh" uptime)
	load=$(echo "$up" | sed 's/.*load average: *\([0-9.]*\).*/\1/')
	[ -n "${FORCE:-}" ] || [ "$(echo "$load < 0.5" | bc)" = 1 ] && break
	tries=$((tries + 1))
	[ $tries -lt 30 ] || { echo "VM 1-minute load $load >= 0.5: not timing" >&2; exit 2; }
	sleep 10
done
echo "VM: $up"
retry "$ssh" "rm -rf $remote && mkdir -p $remote"
# the libraries go in bin/lib, which the default LIBRARY_PATH (%A/lib) covers
retry env SCP=1 "$ssh" -q -r "$dir/bin" "vm:$remote/"
retry env SCP=1 "$ssh" -q -r "$dir/lib" "vm:$remote/bin/"
# . on PATH so profile(1) finds its target in bin/; 255 is ssh failing to connect
for i in 1 2 3; do
	status=0
	"$ssh" "cd $remote/bin && PATH=.:\$PATH timeout -s KILL 900 $*" || status=$?
	[ $status = 255 ] || break
	sleep 10
done
retry "$ssh" "rm -rf $remote"
exit $status
