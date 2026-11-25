#!/bin/sh
# Runs on the RenkuOS VM, in the scratch directory tests/webkit-probe/run.sh copies here: one case
# per call (cases.sh <target-info|typecheck|header|batch|flags|cmake|mixed|mixed-native>), with
# the swiftc in $SWIFTC (default /boot/system/bin/swiftc), the clang and clang++ of the toolchain
# it resolves to, and the VM's own cmake and ninja.
# The flag lists mirror WebKit's Source/cmake/WebKitSwiftFlags.cmake (main): WEBKIT_SWIFT_CXX_INTEROP_FLAGS
# and the shared flags it applies on every platform plus the one non-Apple -Xcc flag; not the
# Apple-only experimental features, -strict-memory-safety or explicit module builds.
# Prints every command before it runs; exits non-zero on the first failure, or if swiftc fell
# back to the legacy C++ driver, which warns.
set -eu
swiftc=${SWIFTC:-/boot/system/bin/swiftc}
tc=$(dirname "$(dirname "$(readlink -f "$swiftc")")")
sources="interop.swift macro.swift shapes.swift"
interop="-cxx-interoperability-mode=default -Xcc -std=c++2b"
shared="-swift-version 6
	-enable-upcoming-feature ExistentialAny -enable-upcoming-feature InternalImportsByDefault
	-enable-upcoming-feature MemberImportVisibility -enable-upcoming-feature NonisolatedNonsendingByDefault
	-default-isolation nonisolated -strict-concurrency=complete
	-Werror ExistentialAny -Werror NoUsage -Werror NoUseUnstructuredThrowingTask
	-Werror UnnecessaryEffectMarker -Werror UnusedImportAccess -Werror VariableNeverMutated
	-Werror ForeignReferenceType -Werror RegionIsolation -Werror SendableClosureCaptures
	-Werror StrictMemorySafety
	-Xcc -fvisibility=hidden -disable-sandbox -Xfrontend -disable-round-trip-debug-types
	-module-cache-path $PWD/SwiftModuleCache -track-system-dependencies -color-diagnostics
	-Xcc -fmodules-validate-system-headers"
# swift-driver's temporary directories go here, removed with this directory.
export TMPDIR=$PWD/tmp
mkdir -p "$TMPDIR"

x() {
	echo "+ $*"
	"$@"
}

# compile <swiftc args...>: runs swiftc -v, prints its output (also kept in compile.out); fails if
# swiftc fails or warns that it is the legacy driver.
compile() {
	cstatus=0
	x "$swiftc" -v "$@" > compile.out 2>&1 || cstatus=$?
	cat compile.out
	if grep -F 'legacy driver' compile.out; then
		echo "swiftc ran the legacy driver"
		return 1
	fi
	return "$cstatus"
}

# configure_build_run <source dir> <build dir> <program> [cmake args...]: configures the source
# dir with the toolchain's clang and clang++, builds it in one cmake --build (ninja -v) and runs
# <build dir>/<program>, keeping its output in run.out.
configure_build_run() {
	src=$1
	dir=$2
	prog=$3
	shift 3
	# shortcut: cmake 4.4.4 on Haiku reports 0 logical cores, so CMakeSwiftInformation.cmake would
	# pass swiftc -j 0, which swift-driver rejects; set the count, also for try_compile (the Swift
	# compiler check), until CMake's Haiku query is fixed.
	x cmake -S "$src" -B "$dir" -G Ninja -DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_C_COMPILER="$tc/bin/clang" -DCMAKE_CXX_COMPILER="$tc/bin/clang++" \
		-DCMAKE_Swift_COMPILER="$swiftc" -DCMAKE_Swift_NUM_THREADS="$(nproc)" \
		-DCMAKE_TRY_COMPILE_PLATFORM_VARIABLES=CMAKE_Swift_NUM_THREADS "$@" > cmake.out 2>&1 ||
		{ cat cmake.out; return 1; }
	cat cmake.out
	x cmake --build "$dir" -v > build.out 2>&1 || { cat build.out; return 1; }
	cat build.out
	if grep -F 'legacy driver' cmake.out build.out; then echo "swiftc ran the legacy driver"; return 1; fi
	echo "+ $dir/$prog > run.out"
	timeout -s KILL 60 "$dir/$prog" > run.out 2>&1 || { cat run.out; return 1; }
	cat run.out
}

# mixed_expected: prints the lines the mixed program must print.
mixed_expected() {
	printf '%s\n' "greet: hello, haiku 12" "vector: [0, 1, 2, 3, 4] size 5 sum 10" \
		"point: -3 4 7" "digit 7: 7" "digit x: nil" "half 8: true 4" "half 3: false odd" \
		"tally: 6 live 1" "tally live after: 0" "thread_local: 1 2 new thread 1 this thread 3" \
		"call_once runs: 1 1" "swift public: 45" "swift internal: 10" "tally live at end: 0" \
		"main call_once: 1"
}

case $1 in
target-info)
	# WebKit's WEBKIT_QUERY_SWIFT_TARGET_INFO adds -target only when CMAKE_Swift_COMPILER_TARGET is set.
	for target in "" "-target aarch64-unknown-haiku"; do
		compile -print-target-info $target
		sed '/^{/,$!d' compile.out > target-info.json
		x cmake -DJSON=target-info.json -P target-info.cmake
	done
	;;
typecheck)
	compile -typecheck -module-name Probe $interop $sources
	;;
header)
	# The flags of WebKitMacros.cmake's WEBKIT_SETUP_SWIFT_AND_GENERATE_SWIFT_CPP_INTEROP_HEADER for
	# Swift 6.3 and later, with -typecheck as WebKit's probe uses it.
	compile -typecheck -module-name Probe $interop -emit-clang-header-path Probe-Swift.h \
		-Xfrontend -emit-clang-header-min-access -Xfrontend internal \
		-Xfrontend -clang-header-expose-decls=has-expose-attr-or-stdlib $sources
	x grep -E 'probeLength|probeInternalTwice' Probe-Swift.h
	[ "$(grep -cE 'probe(Length|InternalTwice)\(' Probe-Swift.h)" -ge 2 ]
	"$swiftc" -print-target-info > target-info.out
	resource=$(sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p' target-info.out)
	x "$tc/bin/clang++" -std=c++2b -fsyntax-only -I. -I"$resource" header-check.cpp
	;;
batch)
	compile -c -module-name Probe $interop -enable-batch-mode -driver-batch-count 2 -j 2 $sources
	jobs=$(grep -c 'swift-frontend -frontend -c ' compile.out)
	echo "frontend jobs: $jobs"
	[ "$jobs" -eq 2 ]
	x ls interop.o macro.o shapes.o
	;;
flags)
	compile -emit-library -module-name Probe $interop $shared $sources -o libProbe.so
	x ls -l libProbe.so
	;;
cmake)
	x cmake --version
	x ninja --version
	configure_build_run cmake build webkit-swift-probe
	grep -qx PASS run.out
	# A WebKit configure that sets the target for its own swiftc (WebKitFeatures.cmake keeps Swift
	# off when cross-compiling without it).
	configure_build_run cmake build-target webkit-swift-probe \
		-DCMAKE_Swift_COMPILER_TARGET=aarch64-unknown-haiku
	grep -qx PASS run.out
	;;
mixed)
	configure_build_run mixed build-mixed mixed
	mixed_expected > expected.out
	x diff -u expected.out run.out
	# Touching a Swift file reruns the header command. swiftc leaves the header alone when its
	# contents do not change, and CMake's restat then skips the C++ that includes it.
	x touch mixed/Exposed.swift
	x cmake --build build-mixed -v > rebuild.out 2>&1 || { cat rebuild.out; exit 1; }
	cat rebuild.out
	x grep -F -- '-emit-clang-header-path' rebuild.out
	# A new exposed function changes the header, so main.cpp must be compiled again.
	echo "+ append mixedAddedLater() to mixed/Exposed.swift"
	printf '\n@_expose(Cxx)\npublic func mixedAddedLater() -> Int { 1 }\n' >> mixed/Exposed.swift
	x cmake --build build-mixed -v > rebuild.out 2>&1 || { cat rebuild.out; exit 1; }
	cat rebuild.out
	x grep -F -- '-emit-clang-header-path' rebuild.out
	x grep -F 'main.cpp.o -c' rebuild.out
	x grep mixedAddedLater build-mixed/MixedSwift-Swift.h
	echo "+ build-mixed/mixed > run.out"
	timeout -s KILL 60 build-mixed/mixed > run.out 2>&1 || { cat run.out; exit 1; }
	cat run.out
	x diff -u expected.out run.out
	;;
mixed-native)
	# The same with native TLS for the C and C++ code and without haiku-emutls-once.o. Needs the
	# TLSDESC-capable runtime_loader. The package's Swift libraries keep emulated TLS, which is
	# fine: they share no TLS variable with this code (notes/05-status.md, section 8).
	configure_build_run mixed build-native mixed -DMIXED_NATIVE_TLS=ON
	mixed_expected > expected.out
	x diff -u expected.out run.out
	if grep -F haiku-emutls-once build.out; then echo "linked haiku-emutls-once.o"; exit 1; fi
	;;
*)
	echo "unknown case $1" >&2
	exit 2
	;;
esac
