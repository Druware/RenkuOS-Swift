#!/bin/sh
# Runs on the RenkuOS VM, in the scratch directory tests/native-swift/run.sh copies here: one case
# per call (cases.sh <version|a|b|c|d|e|f>), with the cross-built toolchain in ./toolchain and only
# the VM's own headers and libraries besides it. swiftc is the legacy C++ driver (there is no
# swift-driver yet, so it warns about that), with -v so its jobs and the link line are printed.
# Prints every command before it runs, and each compile's wall time; exits non-zero on the first
# failure. Every program is run under timeout -s KILL, since a crashed team waits in debug_server.
set -eu
tc=$PWD/toolchain
swiftc=$tc/bin/swiftc
readelf=$tc/bin/llvm-readelf

x() {
	echo "+ $*"
	"$@"
}

# compile <swiftc args...>: runs swiftc -v and prints the wall time in ms.
compile() {
	start=$(date +%s%3N)
	x "$swiftc" -v "$@"
	echo "compile time: $(( $(date +%s%3N) - start )) ms"
}

# run <program> [args...]: runs it, prints stdout and stderr; fails unless it exits 0 and, for
# the self-checking programs, prints PASS.
run() {
	echo "+ $*"
	status=0
	timeout -s KILL 60 "$@" > run.out 2>&1 || status=$?
	cat run.out
	echo "exit status of $1: $status"
	[ "$status" -eq 0 ]
}

case $1 in
version)
	x "$tc/bin/swift-frontend" --version
	"$readelf" -d "$tc/bin/swift-frontend" | grep -E 'NEEDED|RUNPATH'
	;;
a)
	compile hello.swift -o hello
	run ./hello
	;;
b)
	compile smoke.swift -o smoke
	run ./smoke alpha
	grep -qx PASS run.out
	;;
c)
	compile dispatch.swift -o dispatch
	run ./dispatch
	grep -qx PASS run.out
	;;
d)
	compile async.swift -o async
	run ./async
	grep -qx PASS run.out
	;;
e)
	compile foundation.swift -o foundation
	run ./foundation
	grep -qx PASS run.out
	;;
f)
	# A library module from two files, then a program that imports it and links the .so, which
	# runtime_loader finds in %A/lib.
	mkdir -p lib
	compile -emit-library -emit-module -module-name Greeter -parse-as-library \
		greeter/Greeter.swift greeter/Names.swift -o lib/libGreeter.so
	ls -l lib/libGreeter.so Greeter.swiftmodule
	compile main.swift -I . -L lib -lGreeter -o greet
	"$readelf" -d greet | grep -E 'NEEDED|RUNPATH'
	run ./greet
	grep -qx PASS run.out
	;;
*)
	echo "unknown case $1" >&2
	exit 2
	;;
esac
