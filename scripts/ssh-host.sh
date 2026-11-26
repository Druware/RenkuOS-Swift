#!/bin/sh
# RenkuOS-on-Parallels/build-vm/ssh.sh's interface for a plain ssh host instead of the VM, for the
# test runners: HAIKU_SSH=<ssh host> tests/<test>/run.sh. ssh-host.sh [command...] runs ssh,
# SCP=1 ssh-host.sh <src> <dst> runs scp with "vm:" standing for the host, PRINT_IP=1 prints the
# host. HAIKU_REMOTE=<dir> makes the runners put their directory in <dir> instead of /boot/home.
set -eu
host=${HAIKU_SSH:?HAIKU_SSH is not set}
[ -z "${PRINT_IP:-}" ] || { echo "$host"; exit 0; }
if [ -n "${SCP:-}" ]; then
	for a; do
		shift
		case $a in vm:*) a=$host:${a#vm:} ;; esac
		set -- "$@" "$a"
	done
	exec scp "$@"
fi
exec ssh "$host" "$@"
