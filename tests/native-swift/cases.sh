#!/bin/sh
# Runs on the RenkuOS VM, in the scratch directory tests/native-swift/run.sh copies here: one case
# per call (cases.sh <version|a|b|b-O|c|d|d-O|e|f|f-j4|macro|predicate|modules|incr|cxx>), with the
# cross-built toolchain in ./toolchain (or the swiftc in $SWIFTC and the toolchain it resolves to)
# and only the VM's own headers and libraries besides it.
# swiftc is swift-driver (scripts/build-swift-driver-haiku.sh), with -v so its jobs and the link
# line are printed; a compile fails if swiftc fell back to the legacy C++ driver, which warns.
# Prints every command before it runs, and each compile's wall time; exits non-zero on the first
# failure. Every program is run under timeout -s KILL, since a crashed team waits in debug_server.
set -eu
swiftc=${SWIFTC:-$PWD/toolchain/bin/swiftc}
tc=$(dirname "$(dirname "$(readlink -f "$swiftc")")")
readelf=$tc/bin/llvm-readelf
# swift-driver's temporary directories go here, removed with this directory: the ones of jobs it
# execs in place (--version, -help) are never removed by the driver.
export TMPDIR=$PWD/tmp
mkdir -p "$TMPDIR"

x() {
	echo "+ $*"
	"$@"
}

# compile <swiftc args...>: runs swiftc -v, prints its output (also kept in compile.out) and the
# wall time in ms; fails if swiftc fails or warns that it is the legacy driver.
compile() {
	start=$(date +%s%3N)
	cstatus=0
	x "$swiftc" -v "$@" > compile.out 2>&1 || cstatus=$?
	cat compile.out
	echo "compile time: $(( $(date +%s%3N) - start )) ms"
	if grep -F 'legacy driver' compile.out; then
		echo "swiftc ran the legacy driver"
		return 1
	fi
	return "$cstatus"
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
	ls -l "$swiftc"
	x "$swiftc" --version > compile.out 2>&1
	cat compile.out
	if grep -F 'legacy driver' compile.out; then exit 1; fi
	"$readelf" -d "$tc/bin/swift-driver" | grep -E 'NEEDED|RUNPATH'
	# swiftc -help runs swift-help; the legacy C++ driver stays reachable under its own name.
	x "$swiftc" -help > help.out
	head -3 help.out
	x "$tc/bin/swiftc-legacy-driver" --version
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
b-O)
	compile -O smoke.swift -o smoke-O
	run ./smoke-O alpha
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
d-O)
	compile -O async.swift -o async-O
	run ./async-O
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
	# The legacy driver writes the module beside -o (lib/) unless told where.
	compile -emit-library -emit-module -module-name Greeter -parse-as-library \
		-emit-module-path Greeter.swiftmodule \
		greeter/Greeter.swift greeter/Names.swift -o lib/libGreeter.so
	ls -l lib/libGreeter.so Greeter.swiftmodule
	compile main.swift -I . -L lib -lGreeter -o greet
	"$readelf" -d greet | grep -E 'NEEDED|RUNPATH'
	run ./greet
	grep -qx PASS run.out
	;;
f-j4)
	# As f with -j4: the driver runs the per-file frontend jobs in parallel.
	# Built in j4/, so that the program finds this libGreeter.so in its %A/lib.
	mkdir -p j4/lib
	compile -j4 -emit-library -emit-module -module-name Greeter -parse-as-library \
		-emit-module-path j4/Greeter.swiftmodule \
		greeter/Greeter.swift greeter/Names.swift -o j4/lib/libGreeter.so
	compile -j4 main.swift -I j4 -L j4/lib -lGreeter -o j4/greet
	run ./j4/greet
	grep -qx PASS run.out
	;;
macro)
	# The stdlib's @DebugDescription, expanded by the SwiftMacros plugin from
	# lib/swift/host/plugins, which the compiler loads on RenkuOS.
	compile macro.swift -o macro
	"$readelf" -S macro | grep -F .lldbsummaries
	run ./macro
	grep -qx PASS run.out
	;;
predicate)
	# Foundation's macros, expanded on RenkuOS by lib/swift/host/plugins/libFoundationMacros.so:
	# -Rmacro-loading reports where the compiler loaded FoundationMacros from, and
	# -dump-macro-expansions prints what #Predicate and #Expression expanded to.
	status=0
	compile -Xfrontend -Rmacro-loading -Xfrontend -dump-macro-expansions predicate.swift -o predicate \
		> expand.out 2>&1 || status=$?
	cat expand.out
	[ "$status" -eq 0 ]
	grep -F "loaded macro implementation module 'FoundationMacros'" expand.out
	grep -F -e 'FoundationEssentials.Predicate<Package>({' -e 'FoundationEssentials.Expression<Package, Int>({' \
		expand.out
	run ./predicate
	grep -qx PASS run.out
	;;
modules)
	# Two modules in two swiftc invocations: Shapes, a library whose module goes to mods/ and whose
	# .so goes to mods/lib, then a program that imports it through -I and links it through -L
	# (and finds it at run time in its %A/lib).
	mkdir -p mods/lib
	compile -emit-library -emit-module -module-name Shapes -parse-as-library \
		-emit-module-path mods/Shapes.swiftmodule shapes/Shapes.swift -o mods/lib/libShapes.so
	ls -l mods/Shapes.swiftmodule mods/lib/libShapes.so
	compile shapes/app.swift -I mods -L mods/lib -lShapes -o mods/app
	"$readelf" -d mods/app | grep -E 'NEEDED|RUNPATH'
	run ./mods/app
	grep -qx PASS run.out
	;;
incr)
	# -j4 -incremental on a three-file module: a full build, then, after touching b.swift, a rebuild
	# that must run exactly one frontend job, for b.swift (-v prints each job it runs, and
	# -driver-show-incremental why each file is or is not recompiled).
	mkdir -p incr
	cat > incr/ofm.json <<-EOF
	{
	  "": { "swift-dependencies": "incr/Incr.swiftdeps" },
	  "incremental/main.swift": { "object": "incr/main.o", "swift-dependencies": "incr/main.swiftdeps" },
	  "incremental/a.swift": { "object": "incr/a.o", "swift-dependencies": "incr/a.swiftdeps" },
	  "incremental/b.swift": { "object": "incr/b.o", "swift-dependencies": "incr/b.swiftdeps" }
	}
	EOF
	set -- -j4 -incremental -driver-show-incremental -output-file-map incr/ofm.json -module-name Incr \
		incremental/main.swift incremental/a.swift incremental/b.swift -o incr/prog
	compile "$@"
	echo "frontend jobs: $(grep -c -- '-frontend -c' compile.out)"
	[ "$(grep -c -- '-frontend -c' compile.out)" -eq 3 ]
	run ./incr/prog
	grep -qx PASS run.out
	sleep 1
	x touch incremental/b.swift
	compile "$@"
	echo "frontend jobs: $(grep -c -- '-frontend -c' compile.out)"
	[ "$(grep -c -- '-frontend -c' compile.out)" -eq 1 ]
	grep -- '-frontend -c' compile.out | grep -q -- '-primary-file incremental/b.swift'
	run ./incr/prog
	grep -qx PASS run.out
	;;
cxx)
	# C++ interop with no VFS overlay passed: the compiler injects the libstdc++ module map itself
	# and autolinks swiftCxxStdlib (patches/swift.patch). The link line reads the autolink entries
	# from an .autolink file, which -save-temps keeps in $TMPDIR, so that it can be checked.
	# cxx/Joined.h includes <swift/bridging>. swiftc does not search the toolchain's include/, so
	# the swift_lang_bin package links include/swift into /boot/system/develop/headers, and the
	# copied build tree is passed with -I.
	inc=
	[ -n "${SWIFTC:-}" ] || inc=-I$tc/include
	compile -save-temps -cxx-interoperability-mode=default ${inc:+-Xcc "$inc"} -I cxx cxx.swift \
		-o cxx-interop
	if grep -F -- -ivfsoverlay compile.out; then echo "a VFS overlay was passed"; exit 1; fi
	autolink=$(grep -o '@[^ ]*\.autolink' compile.out | head -1)
	autolink=${autolink#@}
	x cat "$autolink"
	grep -qx -- -lswiftCxxStdlib "$autolink"
	run ./cxx-interop
	grep -qx 'joined: 3, 1, 4' run.out
	grep -qx PASS run.out
	;;
*)
	echo "unknown case $1" >&2
	exit 2
	;;
esac
