#!/bin/sh
## @file cases.sh
## @brief Runs on the RenkuOS VM, in the scratch directory tests/swiftpm/run.sh copies here: one case
## per call (cases.sh <init|lib-test|local-dep|c-target|rebuild|release|macro|offline>), with the
## cross-built toolchain in ./toolchain (or the swiftc in $SWIFTC and the toolchain it resolves to).
##
## The SwiftPM commands are run through PATH from the directory of that swiftc, as a user runs
## them. The home directory and TMPDIR are in this directory and every proxy points at a closed
## local port, so SwiftPM writes nothing outside it and cannot fetch anything. Prints every command
## before it runs, and each swift command's wall time; exits non-zero on the first failure. Every
## swift command and program runs under timeout -s KILL, since a crashed team waits in debug_server.
set -eu
swiftc=${SWIFTC:-$PWD/toolchain/bin/swiftc}
bin=$(dirname "$swiftc")
tc=$(dirname "$(dirname "$(readlink -f "$swiftc")")")
readelf=$tc/bin/llvm-readelf
top=$PWD
# Foundation takes the home directory (SwiftPM's ~/.swiftpm) from CFFIXED_USER_HOME, then the
# password database, and only then from HOME.
export HOME=$top/home CFFIXED_USER_HOME=$top/home TMPDIR=$top/tmp PATH=$bin:$PATH
mkdir -p "$HOME" "$TMPDIR"
for v in http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY; do
	export "$v=http://127.0.0.1:9"
done
unset no_proxy NO_PROXY

x() {
	echo "+ $*"
	"$@"
}

## @brief swiftpm <want> <command...>: runs a SwiftPM command (swift build, swift-build, ...) found
## through PATH, prints its output (also kept in spm.out), wall time and exit status. Fails unless the status is <want>, or if the output reports
## a warning, a fetch, an exit by signal or the legacy driver; with <want> 0, also on any error.
## swift build -v prints the manifest's compile as a warning ('<package>': <command>), which is
## allowed.
swiftpm() {
	want=$1
	shift
	start=$(date +%s%3N)
	status=0
	echo "+ $* ($(command -v "$1"))"
	timeout -s KILL 2400 "$@" > spm.out 2>&1 || status=$?
	cat spm.out
	echo "time: $(( $(date +%s%3N) - start )) ms, exit status: $status (want $want)"
	bad='warning:|due to signal|signal code|signalled|legacy driver|Fetching|Cloning|Downloading|Computing version'
	[ "$want" -ne 0 ] || bad="$bad|error:"
	if grep -E "$bad" spm.out | grep -Ev "^warning: '[^']*': [^ ]*/swift-frontend -frontend -c -primary-file [^ ]*/Package\.swift "; then
		echo "unexpected output above"
		return 1
	fi
	[ "$status" -eq "$want" ]
}

## @brief run <want> <program> [args...]: runs it, prints stdout and stderr (kept in run.out);
## fails unless it exits <want>.
run() {
	want=$1
	shift
	echo "+ $*"
	status=0
	timeout -s KILL 60 "$@" > run.out 2>&1 || status=$?
	cat run.out
	echo "exit status of $1: $status (want $want)"
	[ "$status" -eq "$want" ]
}

## @brief has <file> <fixed string>: fails, saying so, unless the file has a line containing it.
has() {
	grep -F -- "$2" "$1" > /dev/null || { echo "missing in $1: $2"; return 1; }
}

## @brief native_layout <dir> [config]: swift build --show-bin-path must be the native build
## system's directory (Swift Build would use .build/out).
native_layout() {
	swiftpm 0 swift build --show-bin-path ${2:+-c "$2"}
	[ "$(cat spm.out)" = "$1/.build/aarch64-unknown-haiku/${2:-debug}" ] ||
		{ echo "not the native build system's bin path"; return 1; }
}

case $1 in
init)
	mkdir exe
	cd exe
	swiftpm 0 swift package init --type executable --name hello
	swiftpm 0 swift build -v
	# This toolchain's ManifestAPI and swiftc, not another one on the PATH.
	has spm.out "-I $tc/lib/swift/pm/ManifestAPI"
	grep -E "^($bin|$tc/bin)/swiftc -module-name hello " spm.out > /dev/null ||
		{ echo "hello was not compiled by $bin/swiftc"; exit 1; }
	native_layout "$PWD"
	swiftpm 0 swift run
	[ "$(tail -1 spm.out)" = "Hello, world!" ]
	# swift run passes the program's exit status on.
	cat > Sources/hello/hello.swift <<-'EOF'
	import Glibc

	@main
	struct hello {
	    static func main() {
	        print("Hello, world!")
	        exit(Int32(CommandLine.arguments.dropFirst().first ?? "0")!)
	    }
	}
	EOF
	swiftpm 3 swift run hello 3
	[ "$(tail -1 spm.out)" = "Hello, world!" ]
	;;
lib-test)
	mkdir lib
	cd lib
	swiftpm 0 swift package init --type library --name Lib --enable-xctest --disable-swift-testing
	printf 'public func greeting() -> String { "hi" }\n' > Sources/Lib/Lib.swift
	cat > Tests/LibTests/LibTests.swift <<-'EOF'
	import XCTest
	@testable import Lib

	final class LibTests: XCTestCase {
	    func testPasses() { XCTAssertEqual(greeting(), "hi") }
	}
	EOF
	swiftpm 0 swift test
	has spm.out "Executed 1 test, with 0 failures"
	has spm.out "'LibTests.testPasses' passed"
	cat > Tests/LibTests/LibTests.swift <<-'EOF'
	import XCTest
	@testable import Lib

	final class LibTests: XCTestCase {
	    func testPasses() { XCTAssertEqual(greeting(), "hi") }
	    func testFails() { XCTAssertEqual(greeting(), "bye", "deliberate failure") }
	}
	EOF
	swiftpm 1 swift test
	has spm.out "Executed 2 tests, with 1 failure"
	has spm.out "XCTAssertEqual failed"
	has spm.out "deliberate failure"
	has spm.out "'LibTests.testFails' failed"
	has spm.out "'LibTests.testPasses' passed"
	;;
local-dep)
	cd app
	swiftpm 0 swift package show-dependencies
	has spm.out "greeter<$top/greeter@unspecified>"
	swiftpm 0 swift build
	has spm.out "Compiling Greeter Greeter.swift"
	native_layout "$PWD"
	run 0 .build/debug/app
	has run.out PASS
	;;
c-target)
	cd cmix
	# swift-build by its bare name, as a shell starts it: from /boot/system/bin for the installed
	# package, where it is a symlink, it must still find the toolchain's clang and ManifestAPI.
	swiftpm 0 swift-build -v
	# The C file is compiled by this toolchain's clang, with no TLS relocation (emulated TLS).
	grep -E "^($bin|$tc/bin)/clang .* -c $PWD/Sources/CRing/cring\.c " spm.out > /dev/null ||
		{ echo "cring.c was not compiled by this toolchain's clang"; exit 1; }
	obj=.build/debug/CRing.build/cring.c.o
	if "$readelf" -r "$obj" | grep R_AARCH64_TLS; then echo "TLS relocations in $obj"; exit 1; fi
	"$readelf" -s "$obj" | grep -F __emutls_v.pushes
	run 0 .build/debug/cmix
	has run.out PASS
	;;
rebuild)
	mkdir rebuild
	cd rebuild
	swiftpm 0 swift package init --type executable --name rebuild
	printf 'func a() -> Int { 1 }\n' > Sources/rebuild/a.swift
	printf 'func b() -> Int { 2 }\n' > Sources/rebuild/b.swift
	cat > Sources/rebuild/rebuild.swift <<-'EOF'
	@main
	struct rebuild {
	    static func main() { print(a() + b() == 3 ? "PASS" : "FAIL") }
	}
	EOF
	swiftpm 0 swift build -v
	echo "compiled: $(grep -o -- '-frontend -c .*' spm.out | grep -o -- '-primary-file [^ ]*' | sort -u | tr '\n' ' ')"
	run 0 .build/debug/rebuild
	has run.out PASS
	sleep 1
	x touch Sources/rebuild/b.swift
	swiftpm 0 swift build -v
	primaries=$(grep -o -- '-frontend -c .*' spm.out | grep -o -- '-primary-file [^ ]*' | sort -u)
	echo "compiled after the touch: $primaries"
	[ "$primaries" = "-primary-file $PWD/Sources/rebuild/b.swift" ]
	run 0 .build/debug/rebuild
	has run.out PASS
	swiftpm 0 swift build -v
	echo "compiled with nothing changed: $(grep -c -- '-frontend -c' spm.out || true)"
	if grep -- '-frontend -c' spm.out > /dev/null; then echo "recompiled with nothing changed"; exit 1; fi
	;;
release)
	cp -R cmix rel
	cd rel
	swiftpm 0 swift build -c release -v
	grep -E "^($bin|$tc/bin)/swiftc -module-name cmix .* -O( |$)" spm.out > /dev/null ||
		{ echo "cmix was not compiled with -O"; exit 1; }
	if grep -E -- '-Onone' spm.out > /dev/null; then echo "-Onone in a release build"; exit 1; fi
	native_layout "$PWD" release
	run 0 .build/release/cmix
	has run.out PASS
	;;
macro)
	cd macro
	swiftpm 0 swift build -v
	# The client is compiled with the macro plugin that this build linked.
	has spm.out "StringifyMacros-tool#StringifyMacros"
	native_layout "$PWD"
	run 0 .build/debug/client
	has run.out "6 * 7 = 42"
	has run.out PASS
	;;
offline)
	# Control: a remote dependency (a closed local port) must show up as a fetch and fail.
	mkdir -p remote/Sources/remote
	cat > remote/Package.swift <<-'EOF'
	// swift-tools-version: 6.0
	import PackageDescription

	let package = Package(
	    name: "remote",
	    dependencies: [.package(url: "http://127.0.0.1:9/none.git", from: "1.0.0")],
	    targets: [.executableTarget(name: "remote")]
	)
	EOF
	echo 'print("unreachable")' > remote/Sources/remote/main.swift
	echo "+ swift package resolve (in remote/)"
	status=0
	(cd remote && timeout -s KILL 600 swift package resolve) > control.out 2>&1 || status=$?
	cat control.out
	echo "exit status: $status (want non-zero)"
	[ "$status" -ne 0 ]
	has control.out "Fetching http://127.0.0.1:9/none.git"
	if grep -F "Fetched http://127.0.0.1:9/none.git" control.out; then echo "a failed fetch was reported as done"; exit 1; fi
	# The cases that ran before this one, in this directory.
	checked=0
	for d in exe lib app cmix rebuild rel macro; do
		[ -d "$d/.build" ] || continue
		checked=$((checked + 1))
		echo "== $d"
		left=$(find "$d/.build/repositories" "$d/.build/checkouts" "$d/.build/artifacts" -mindepth 1 2>/dev/null)
		[ -z "$left" ] || { echo "fetched into $d/.build: $left"; exit 1; }
		if grep -E '"kind" : "(remoteSourceControl|localSourceControl|registry)"' "$d/.build/workspace-state.json"; then
			echo "a non-local dependency in $d"
			exit 1
		fi
		grep -F '"kind" : ' "$d/.build/workspace-state.json" || echo "no dependencies"
		[ ! -e "$d/Package.resolved" ] || grep -F '"pins" : [ ]' "$d/Package.resolved" ||
			{ echo "$d/Package.resolved pins something"; cat "$d/Package.resolved"; exit 1; }
	done
	[ "$checked" -gt 0 ] || { echo "no case ran before offline"; exit 1; }
	logs=$(ls ./*.log | grep -v '^\./offline\.log$')
	echo "logs: $logs"
	# shellcheck disable=SC2086 # $logs is a list of file names
	if grep -E 'Fetching|Fetched|Cloning|Downloading|Computing version|Updating https?:' $logs; then
		echo "a case fetched something"
		exit 1
	fi
	# Only the control may have used SwiftPM's shared repository cache.
	repos=$(ls "$HOME/.cache/org.swift.swiftpm/repositories" 2>/dev/null | grep -v '^none-' || true)
	[ -z "$repos" ] || { echo "in the repository cache: $repos"; exit 1; }
	;;
*)
	echo "unknown case $1" >&2
	exit 2
	;;
esac
