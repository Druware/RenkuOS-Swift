#!/bin/sh
# Run dispatch-perf builds (tests/dispatch-perf/build.sh <name> ...) inside a RenkuOS image under
# QEMU/hvf, for builds that need a runtime_loader the shared VM does not have (native TLS).
# Usage: run-qemu.sh <image> <rounds> <name>... [-- <benchmark args>]
# Clones <image> (cp -c) to build/dispatch-perf/qemu/work.image, puts each build in
# /boot/home/dperf/<name> and a launch job on it with bfs_shell (run in the local
# renkuos-cross-compiler image, from the renkuos-user-tbi volume, read-only), boots it with
# -snapshot and prints the results the guest writes to the serial console ("dperf:" lines).
# The guest runs bench_prim and bench_dispatch of every build, <rounds> times, interleaved,
# each for at most $TMO seconds (default 900); a hung one is reported with its threads.
# Needs: qemu-system-aarch64 and EDK2 from Homebrew, Docker.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
image=$1; rounds=$2; shift 2
names=; args=
while [ $# -gt 0 ]; do
	[ "$1" = -- ] && { shift; args=$*; break; }
	names="$names $1"; shift
done
q=$root/build/dispatch-perf/qemu
tmo=${TMO:-900}
payload=$q/payload
rm -rf "$payload"; mkdir -p "$payload"
for n in $names; do
	mkdir -p "$payload/$n"
	cp "$root/build/dispatch-perf/$n/bin/"* "$payload/$n/"
	cp -R "$root/build/dispatch-perf/$n/lib" "$payload/$n/lib"
done
cat > "$payload/guest-run.sh" <<EOF
#!/bin/sh
# launched at boot: waits for the desktop, runs the benchmarks, reports on the serial console
out() { sed 's/^/dperf: /' > /dev/dprintf; }
for i in \$(seq 120); do roster 2>/dev/null | grep -q Deskbar && break; sleep 2; done
sleep 20
# run <command...>: runs it for at most $tmo s; if it is still running then, reports its
# threads and the syslog's last lines before killing it
run() {
	"\$@" > run.out 2>&1 &
	p=\$!; i=0
	while kill -0 \$p 2>/dev/null && [ \$i -lt $tmo ]; do sleep 1; i=\$((i + 1)); done
	cat run.out
	if kill -0 \$p 2>/dev/null; then
		echo "HUNG after ${tmo}s: \$*"
		ps | grep -iE "bench_|DispatchWorker|pthread" | grep -v grep
		tail -15 /var/log/syslog
		kill -9 \$p
	fi
}
for r in \$(seq $rounds); do
	for n in$names; do
		cd /boot/home/dperf/\$n
		{ echo "-- round \$r \$n: \$(uptime)"
		  run ./bench_prim $args
		  run ./bench_dispatch $args; } 2>&1 | out
	done
done
echo "-- done" | out
EOF
cat > "$q/job" <<-'EOF'
	job x-vnd.RenkuOS-dperf {
		launch /bin/sh /boot/home/dperf/guest-run.sh
		on initial_volumes_mounted
	}
	EOF

# the BFS partition's offset, from the MBR
offset=
for i in 0 1 2 3; do
	entry=$((446 + 16 * i))
	type=$(od -An -tu1 -j $((entry + 4)) -N1 "$image" | tr -d ' ')
	if [ "$type" = 235 ]; then
		offset=$(($(od -An -tu4 -j $((entry + 8)) -N4 "$image" | tr -d ' ') * 512))
	fi
done
[ -n "$offset" ] || { echo "no BFS partition in $image" >&2; exit 1; }
rm -f "$q/work.image"
cp -c "$image" "$q/work.image"
{
	echo "mkdir -p /myfs/system/settings/launch"
	echo "cp :/q/job /myfs/system/settings/launch/dperf"
	(cd "$payload" && find . -type d | sed 's|^\.|mkdir -p /myfs/home/dperf|')
	(cd "$payload" && find . -type f | sed 's|^\./\(.*\)|cp :/q/payload/\1 /myfs/home/dperf/\1|')
	echo quit
} > "$q/bfs-commands"
# bfs_shell keeps host-file attributes in generated.arm64/attributes, which must be writable:
# a tmpfs over it leaves the read-only volume untouched.
docker run --rm -i -v renkuos-user-tbi:/w:ro --tmpfs /w/src/generated.arm64/attributes \
	-v "$q:/q" renkuos-cross-compiler:arm64-master-native \
	/w/src/generated.arm64/objects/linux/arm64/release/tools/bfs_shell/bfs_shell \
	--start-offset "$offset" /q/work.image < "$q/bfs-commands" > "$q/bfs.log" 2>&1
grep -q Error "$q/bfs.log" && { cat "$q/bfs.log"; exit 1; }

log=$q/serial.log; : > "$log"
qemu-system-aarch64 -M virt -accel hvf -cpu host -m 2048 -smp 4 \
	-bios /opt/homebrew/share/qemu/edk2-aarch64-code.fd -snapshot \
	-drive file="$q/work.image",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
	-device ramfb -display none -no-reboot -serial file:"$log" &
qemu=$!
trap 'kill $qemu 2>/dev/null; rm -f "$q/work.image"' EXIT
t=0
while [ $t -lt 7200 ]; do
	grep -aq 'dperf: -- done' "$log" && break
	grep -aqE 'Kernel Debugging Land|^PANIC:' "$log" && { echo "KDL/PANIC"; break; }
	kill -0 $qemu 2>/dev/null || { echo "QEMU exited"; break; }
	sleep 5; t=$((t + 5))
done
echo "after ${t}s"
grep -a 'dperf:' "$log" | sed 's/^.*dperf: //'
