#!/bin/sh
# Self-host test: rebuild libdispatch (C and BlocksRuntime), the Swift stdlib (Core,
# SwiftOnoneSupport, Glibc, _StringProcessing, RegexBuilder, Synchronization, _Concurrency on the
# dispatch executor, Observation, the C++ interop overlays Cxx and CxxStdlib) and libdispatch's
# Swift Dispatch overlay from source natively on RenkuOS, with the RenkuOS-hosted toolchain
# (clang, clang++, swiftc, lld) and CMake and ninja on the RenkuOS-build VM, then compile and run
# tests/swift-hello and tests/concurrency against the natively built SDK. Runs on the Mac and
# drives the VM over ssh.sh.
# The configuration mirrors build-libdispatch-haiku.sh and build-stdlib-haiku.sh, without the
# cross-only parts: no sysroot, target or linker flags (the native clang defaults to emulated TLS
# and --no-rosegment -z norelro), no glibc or libstdc++ VFS overlay (the native swift-frontend
# injects glibc.modulemap and libstdcxx.modulemap for Haiku itself), interface verification left
# on, and no Xcode shortcuts.
# Steps (default: all, in this order):
#   copy   the toolchain directory and the three patched working trees (.git left out, not
#          modified) to /boot/home/swift-selfhost on the VM;
#   build  libdispatch C libraries, then the stdlib (installed to sdk/usr), then the overlay and
#          libdispatch's install into sdk/usr, run on the VM under nohup; times in logs/times.txt;
#   test   compile the test programs with the native swiftc and -resource-dir sdk/usr/lib/swift,
#          run them, and show with strace which libswiftCore.so each program loaded; then
#          tests/native-swift/foundation.swift against the native stdlib plus the cross-built
#          Foundation (a copy of the toolchain's lib/swift with the native haiku/ over it); then
#          tests/cxx-interop's cases and tests/native-swift/cxx.swift, compiled with the installed
#          /boot/system/bin/swiftc (swift_lang_bin) and -resource-dir sdk/usr/lib/swift, which
#          must load Cxx and CxxStdlib from the native SDK;
#   fetch  copy logs/ and a manifest of the native SDK to build/selfhost, write the same
#          manifest of the cross-built SDK there, and their size differences in
#          cross-size-diff.txt;
#   clean  delete the scratch directory on the VM.
# Usage: selfhost-stdlib-on-renkuos.sh [step...]; BUILD_STEPS="..." picks build substeps
# (dispatch_configure dispatch_c stdlib_configure stdlib_build stdlib_install overlay manifest).
# Needs: build/haiku-arm64-toolchain (build-toolchain-all.sh), the VM up
# (RenkuOS-on-Parallels/build-vm), about 15 GiB free there. Uses -j8 (RenkuOS-build has 8
# vCPUs; VM=<name> runs it on another VM, still at -j8).
# Known hang (RenkuOS libroot bug, fixed by fix/vfork-heap-safe): vfork() copied a heap or env
# lock that another thread held into the child, so swift-driver's forked child sometimes blocked
# in mutex_lock("heap mutex") before exec; the overlay's "-j 8 -num-threads 8" compile hung in 5
# of 10 runs, "-j 1" in none. On an OS built without that fix the build step then waits forever:
# kill the swiftc team with 1-3 threads on the VM (ps -a; the driver has more) and rerun with
# BUILD_STEPS="overlay manifest".
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
ssh=$(cd "$root/../RenkuOS-on-Parallels/build-vm" && pwd)/ssh.sh
tc=$root/build/haiku-arm64-toolchain/usr
out=$root/build/selfhost
R=/boot/home/swift-selfhost
steps=${*:-"copy build test fetch clean"}
mkdir -p "$out"

# The VM-side build. Each substep's output goes to logs/<substep>.log; it stops at the first
# failure and writes the result to $R/done, which the Mac side waits for.
cat > "$out/build-on-vm.sh" <<-'EOF'
	#!/bin/sh
	set -u
	R=/boot/home/swift-selfhost
	tc=$R/toolchain/usr src=$R/src b=$R/build sdk=$R/sdk/usr logs=$R/logs
	# swift-driver's temporary files and the default module cache (XDG_CACHE_HOME, else
	# ~/.cache) stay in the scratch directory.
	export TMPDIR=$R/tmp XDG_CACHE_HOME=$R/tmp/cache
	mkdir -p "$TMPDIR" "$logs" "$b"

	timed() {
		name=$1
		shift
		start=$(date +%s)
		"$@" > "$logs/$name.log" 2>&1
		status=$?
		echo "$name status=$status seconds=$(( $(date +%s) - start ))" >> "$logs/times.txt"
		[ "$status" -eq 0 ] || { echo "FAILED $name" > "$R/done"; exit 1; }
	}

	dispatch_configure() {
		# shortcut: as in build-libdispatch-haiku.sh, the native clang's Haiku driver also puts
		# GCC's develop/headers/gcc/include on the path, whose stdatomic.h rejects the _Atomic
		# pointers libdispatch uses. Drop with the driver fix named there.
		fix=$b/include-fix
		mkdir -p "$fix"
		printf '%s\n' '#pragma push_macro("__STDC_HOSTED__")' '#undef __STDC_HOSTED__' \
			'#define __STDC_HOSTED__ 0' '#include_next <stdatomic.h>' \
			'#pragma pop_macro("__STDC_HOSTED__")' > "$fix/stdatomic.h"
		# The overlay is compiled against the native stdlib in sdk/usr (built after the C
		# libraries), not the toolchain's own. CMake's Swift check would link a program before
		# that stdlib exists, so it is skipped as in the cross build.
		# shortcut: CMake finds 0 logical cores on Haiku, and its Ninja Swift rule then passes
		# swiftc "-j 0", which swiftc rejects; 8 is the VM's vCPU count. Drop once CMake's
		# cmake_host_system_information counts CPUs on Haiku.
		cmake -G Ninja -S "$src/swift-corelibs-libdispatch" -B "$b/libdispatch" \
			-DCMAKE_BUILD_TYPE=Release \
			-DCMAKE_C_COMPILER="$tc/bin/clang" -DCMAKE_CXX_COMPILER="$tc/bin/clang++" \
			-DCMAKE_AR="$tc/bin/llvm-ar" -DCMAKE_RANLIB="$tc/bin/llvm-ranlib" \
			-DCMAKE_C_FLAGS="-isystem $fix" -DCMAKE_CXX_FLAGS="-isystem $fix" \
			-DCMAKE_Swift_COMPILER="$tc/bin/swiftc" -DCMAKE_Swift_COMPILER_WORKS=YES \
			-DCMAKE_Swift_FLAGS="-resource-dir $sdk/lib/swift" -DCMAKE_Swift_NUM_THREADS=8 \
			-DCMAKE_INSTALL_PREFIX="$sdk" \
			-DENABLE_SWIFT=YES -DBUILD_TESTING=NO -DENABLE_DTRACE=NO
	}
	dispatch_c() { ninja -C "$b/libdispatch" -j8 dispatch BlocksRuntime; }

	# As build-stdlib-haiku.sh; -Wno-error=c++98-compat-extra-semi is for Haiku's own
	# <sys/cdefs.h>, so it is needed natively too. LLVM_DIR is the toolchain's installed LLVM
	# package, not a build tree as in the cross build, so LLVM_BUILD_LIBRARY_DIR (which only a
	# build tree's LLVMConfig sets, and swift's standalone config requires) is given by hand.
	# shortcut: that LLVM was built with zlib, so swift's CMake does find_package(ZLIB REQUIRED)
	# although the stdlib never uses it, and the VM has libz but not zlib_devel's headers. The
	# library and an empty include directory satisfy the check; a recipe would require
	# devel:libz instead.
	stdlib_configure() {
		mkdir -p "$b/no-zlib-headers"
		cmake -G Ninja -S "$src/swift" -B "$b/stdlib" \
			-DCMAKE_BUILD_TYPE=Release \
			-DCMAKE_C_COMPILER="$tc/bin/clang" -DCMAKE_CXX_COMPILER="$tc/bin/clang++" \
			-DCMAKE_AR="$tc/bin/llvm-ar" -DCMAKE_RANLIB="$tc/bin/llvm-ranlib" \
			-DCMAKE_INSTALL_PREFIX="$sdk" \
			-DCMAKE_Swift_COMPILER=CMAKE_Swift_COMPILER-NOTFOUND \
			-DLLVM_DIR="$tc/lib/cmake/llvm" -DLLVM_BUILD_LIBRARY_DIR="$tc/lib" \
			-DZLIB_LIBRARY=/boot/system/lib/libz.so.1 -DZLIB_INCLUDE_DIR="$b/no-zlib-headers" \
			-DSWIFT_HOST_VARIANT_SDK=HAIKU -DSWIFT_HOST_VARIANT_ARCH=aarch64 \
			-DSWIFT_SDKS=HAIKU -DSWIFT_PRIMARY_VARIANT_SDK=HAIKU -DSWIFT_PRIMARY_VARIANT_ARCH=aarch64 \
			-DSWIFT_NATIVE_SWIFT_TOOLS_PATH="$tc/bin" \
			-DSWIFT_NATIVE_CLANG_TOOLS_PATH="$tc/bin" \
			-DSWIFT_NATIVE_LLVM_TOOLS_PATH="$tc/bin" \
			-DSWIFT_BUILD_RUNTIME_WITH_HOST_COMPILER=YES \
			-DSWIFT_USE_LINKER=lld \
			-DSWIFT_INCLUDE_TOOLS=NO -DSWIFT_INCLUDE_TESTS=NO -DSWIFT_INCLUDE_DOCS=NO \
			-DSWIFT_BUILD_SOURCEKIT=NO -DSWIFT_BUILD_REMOTE_MIRROR=NO \
			-DSWIFT_BUILD_DYNAMIC_STDLIB=YES -DSWIFT_BUILD_STATIC_STDLIB=NO \
			-DSWIFT_BUILD_DYNAMIC_SDK_OVERLAY=YES -DSWIFT_BUILD_STATIC_SDK_OVERLAY=NO \
			-DSWIFT_STDLIB_ASSERTIONS=NO -DSWIFT_STDLIB_BUILD_PRIVATE=NO \
			-DSWIFT_STDLIB_EXTRA_C_COMPILE_FLAGS=-Wno-error=c++98-compat-extra-semi \
			-DSWIFT_ENABLE_EXPERIMENTAL_STRING_PROCESSING=YES \
			-DSWIFT_PATH_TO_STRING_PROCESSING_SOURCE="$src/swift-experimental-string-processing" \
			-DSWIFT_ENABLE_EXPERIMENTAL_CONCURRENCY=YES \
			-DSWIFT_STDLIB_SINGLE_THREADED_CONCURRENCY=NO -DSWIFT_CONCURRENCY_GLOBAL_EXECUTOR=dispatch \
			-DSWIFT_ENABLE_SYNCHRONIZATION=YES \
			-DSWIFT_ENABLE_EXPERIMENTAL_DISTRIBUTED=NO -DSWIFT_ENABLE_EXPERIMENTAL_OBSERVATION=YES \
			-DSWIFT_ENABLE_EXPERIMENTAL_DIFFERENTIABLE_PROGRAMMING=NO \
			-DSWIFT_ENABLE_BACKTRACING=NO -DSWIFT_ENABLE_RUNTIME_MODULE=NO -DSWIFT_ENABLE_VOLATILE=NO \
			-DSWIFT_ENABLE_DISPATCH=YES -DSWIFT_PATH_TO_LIBDISPATCH_SOURCE="$src/swift-corelibs-libdispatch" \
			-Ddispatch_DIR="$b/libdispatch/cmake/modules" \
			-DSWIFT_ENABLE_EXPERIMENTAL_CXX_INTEROP=YES
	}
	# swift-stdlib-haiku is not in "all" but owns the libstdc++ modulemap copy install expects.
	stdlib_build() { ninja -C "$b/stdlib" -j8 all swift-stdlib-haiku; }
	stdlib_install() { ninja -C "$b/stdlib" -j8 install; }
	overlay() { ninja -C "$b/libdispatch" -j8 install; }

	# One line per file under sdk/usr/lib/swift: size and path; then NEEDED, SONAME and RUNPATH
	# of every shared library.
	manifest() {
		cd "$sdk/lib/swift" &&
		find . \( -type f -o -type l \) -exec stat -c '%s %n' {} + | sort -k2 > "$logs/manifest.txt" &&
		for f in haiku/*.so; do
			echo "== $f"
			"$tc/bin/llvm-readelf" -d "$f" | grep -E 'NEEDED|SONAME|RUNPATH' | sed 's/^ *0x[0-9a-f]* //'
		done > "$logs/dynamic.txt" &&
		du -sh "$b/libdispatch" "$b/stdlib" "$sdk" > "$logs/sizes.txt"
	}

	for s in ${*:-dispatch_configure dispatch_c stdlib_configure stdlib_build stdlib_install overlay manifest}; do
		timed "$s" "$s"
	done
	echo OK > "$R/done"
	EOF

# The VM-side tests, run in $R/tests with the native SDK in $R/sdk/usr.
cat > "$out/test-on-vm.sh" <<-'EOF'
	#!/bin/sh
	set -u
	R=/boot/home/swift-selfhost
	tc=$R/toolchain/usr sdk=$R/sdk/usr
	swiftc=$tc/bin/swiftc
	export TMPDIR=$R/tmp XDG_CACHE_HOME=$R/tmp/cache
	cd "$R/tests"
	mkdir -p bin
	fail=0

	# compile <resource dir> <output> <swiftc args...>
	compile() {
		res=$1 o=$2
		shift 2
		echo "+ swiftc -resource-dir $res $* -o $o"
		"$swiftc" -resource-dir "$res" "$@" -o "bin/$o" || { echo "compile of $o failed"; fail=1; return 1; }
		"$tc/bin/llvm-readelf" -d "bin/$o" | grep -E 'NEEDED|RUNPATH' | sed 's/^ *0x[0-9a-f]* //'
		if "$tc/bin/llvm-readelf" -r "bin/$o" | grep R_AARCH64_TLS; then echo "TLS relocations in $o"; fail=1; fi
	}
	# run <expect: zero|nonzero|pass|lines> <program> [args...]: runs it, prints status, stdout and
	# stderr, then the Swift and dispatch libraries runtime_loader opened for it (strace -l).
	# lines: stdout must be exactly what expected <program> prints.
	# A crashed team waits in debug_server, so the expected crash gets 15 s, and no strace: a
	# crashed team traced by strace stays stopped after strace is killed, holding the pipe.
	run() {
		expect=$1 p=$2
		shift 2
		echo "-- $p $*"
		status=0
		limit=120
		[ "$expect" = nonzero ] && limit=15
		timeout -s KILL "$limit" "bin/$p" "$@" > run.out 2> run.err || status=$?
		echo "exit status: $status"
		echo "[stdout]"; cat run.out
		echo "[stderr]"; cat run.err
		case $expect in
		zero) [ "$status" -eq 0 ] || fail=1 ;;
		nonzero) [ "$status" -ne 0 ] || fail=1 ;;
		pass) [ "$status" -eq 0 ] && grep -qx PASS run.out || fail=1 ;;
		lines) [ "$status" -eq 0 ] && [ "$(cat run.out)" = "$(expected "$p")" ] || { echo "expected:"; expected "$p"; fail=1; } ;;
		esac
		[ "$expect" = nonzero ] && return
		echo "[libraries opened]"
		timeout -s KILL 120 strace -l --no-color -e open "bin/$p" "$@" 2>&1 |
			sed -n 's/.*open(0xffffff9c, "\([^"]*\.so\)".*/\1/p' | grep -E 'swift|dispatch|Blocks|Foundation'
	}

	res=$sdk/lib/swift
	echo "== TLS relocations in the native SDK"
	for f in "$res"/haiku/*.so "$res"/haiku/*.a; do
		"$tc/bin/llvm-readelf" -r "$f" | grep -q R_AARCH64_TLS && { echo "TLS relocations in $f"; fail=1; }
	done
	echo "checked: $(ls "$res"/haiku/*.so "$res"/haiku/*.a | wc -l) libraries"

	echo "== swift-hello"
	compile "$res" hello swift-hello/hello.swift && run zero hello
	compile "$res" smoke swift-hello/smoke.swift && { run pass smoke alpha; run nonzero smoke --trap; }
	compile "$res" optional swift-hello/optional.swift && run pass optional
	compile "$res" platform -parse-as-library swift-hello/platform.swift && run pass platform "$PWD/bin/platform"
	echo "== concurrency"
	for t in parallel actor waiting mainactor dispatch; do
		compile "$res" "$t" -O "concurrency/$t.swift" && run pass "$t"
	done
	echo "== RESULT (native SDK): $([ "$fail" -eq 0 ] && echo PASS || echo FAIL)"

	# Foundation is not rebuilt: the native stdlib and Dispatch over a copy of the toolchain's
	# lib/swift, which keeps the cross-built Foundation. Reported separately.
	echo "== foundation (native stdlib + cross-built Foundation)"
	# Only haiku/ is replaced: the rest is the same source, and lib/swift/clang points at ../clang.
	rm -rf combo && mkdir -p combo/lib && cp -R "$tc/lib/swift" combo/lib/ && ln -s "$tc/lib/clang" combo/lib/clang
	cp -R "$res"/haiku/. combo/lib/swift/haiku/
	cmp combo/lib/swift/haiku/libswiftCore.so "$res/haiku/libswiftCore.so" && echo "combo libswiftCore.so is the native one"
	ffail=$fail
	compile "$PWD/combo/lib/swift" foundation foundation.swift && run pass foundation
	echo "== RESULT (foundation combo): $([ "$fail" -eq "$ffail" ] && echo PASS || echo FAIL)"

	# C++ interop against the native Cxx, CxxStdlib, libcxxshim and libstdc++ module map, with the
	# installed swiftc and the clang++ beside it, and no VFS overlay. The cases and their build
	# follow tests/cxx-interop/run.sh, whose expected() gives the lines each must print.
	echo "== C++ interop (native SDK, /boot/system/bin/swiftc)"
	cfail=$fail
	# compile set res to the combo's lib/swift.
	res=$sdk/lib/swift swiftc=/boot/system/bin/swiftc
	stc=$(dirname "$(dirname "$(readlink -f "$swiftc")")")
	eval "$(sed -n '/^expected() {/,/^}/p' cxx-interop/run.sh)"
	# swiftToCxx/, which the generated header includes, is copied by the compiler build, not built
	# by the stdlib, so it comes from the installed toolchain.
	cxx() {
		echo "+ clang++ $*"
		"$stc/bin/clang++" -std=c++2b -O1 -fPIC -Icxx-interop -I"$stc/lib/swift" "$@" ||
			{ echo "clang++ failed"; fail=1; return 1; }
	}
	# icompile <output> <swiftc args...>: compile with interop on; -Rmodule-loading names the file
	# of every module loaded, and each one under a lib/swift must be in the native SDK.
	icompile() {
		o=$1
		shift
		compile "$res" "$o" -cxx-interoperability-mode=default -Icxx-interop -diagnostic-style llvm \
			-Xfrontend -Rmodule-loading "$@" 2> remarks.txt
		status=$?
		grep -v ': remark: ' remarks.txt
		grep -E "remark: loaded module '(Cxx|CxxStdlib|CxxShim|CxxStdlibShim)'" remarks.txt
		if grep -o "'[^']*/lib/swift/[^']*'" remarks.txt | grep -v "^'$res/"; then
			echo "modules outside the native SDK loaded for $o"
			fail=1
			return 1
		fi
		return "$status"
	}
	for c in structs templates stdtypes sharedref; do
		icompile "$c" "cxx-interop/$c.swift" && run lines "$c"
	done
	icompile modern -Xcc -std=c++2b cxx-interop/modern.swift && run lines modern
	icompile expose.o -parse-as-library -module-name Expose -emit-clang-header-path bin/expose-Swift.h \
		-Xfrontend -emit-clang-header-min-access -Xfrontend internal -c cxx-interop/expose.swift &&
		cxx -Ibin -c cxx-interop/expose-main.cpp -o bin/expose-main.o &&
		icompile expose bin/expose.o bin/expose-main.o && run lines expose
	cxx -c cxx-interop/exception.cpp -o bin/exception-cxx.o &&
		icompile exception cxx-interop/exception.swift bin/exception-cxx.o && run lines exception
	# The default emulated TLS needs the package's haiku-emutls-once.o (scripts/haiku-emutls-once.cpp).
	cxx -c cxx-interop/tls.cpp -o bin/tls-cxx.o &&
		icompile tls cxx-interop/tls.swift bin/tls-cxx.o "$stc/lib/haiku-emutls-once.o" && run lines tls
	# tests/native-swift's cxx case: a header of its own that includes <swift/bridging>.
	icompile cxx-joined -Inative-swift/cxx native-swift/cxx.swift && run pass cxx-joined
	echo "== RESULT (C++ interop): $([ "$fail" -eq "$cfail" ] && echo PASS || echo FAIL)"
	exit "$fail"
	EOF

for step in $steps; do
	echo "== $step $(date '+%H:%M:%S')"
	case $step in
	copy)
		"$ssh" "rm -rf $R && mkdir -p $R/toolchain $R/src $R/tests"
		# tar keeps the toolchain's symlinks. --no-xattrs and COPYFILE_DISABLE leave out macOS
		# metadata: without the latter, bsdtar adds AppleDouble ._* files, which globs in the
		# string-processing sources pick up as C and Swift files.
		export COPYFILE_DISABLE=1
		tar --no-xattrs -C "$tc/.." -cf - usr | "$ssh" "tar -C $R/toolchain -xf -"
		tar --no-xattrs --exclude .git -C "$root" -cf - \
			swift swift-experimental-string-processing swift-corelibs-libdispatch |
			"$ssh" "tar -C $R/src -xf -"
		tar --no-xattrs -C "$root/tests" -cf - swift-hello concurrency cxx-interop \
			native-swift/cxx.swift native-swift/cxx |
			"$ssh" "tar -C $R/tests -xf -"
		SCP=1 "$ssh" -q "$root/tests/native-swift/foundation.swift" "vm:$R/tests/"
		"$ssh" "du -sh $R/toolchain $R/src; df -h /boot/home | grep -E 'Free|Total'"
		;;
	build)
		SCP=1 "$ssh" -q "$out/build-on-vm.sh" "vm:$R/build-on-vm.sh"
		# nohup: the build survives a dropped ssh session.
		"$ssh" "cd $R && rm -f done && nohup sh build-on-vm.sh ${BUILD_STEPS:-} > /dev/null 2>&1 < /dev/null &"
		until "$ssh" "test -f $R/done" 2> /dev/null; do sleep 60; done
		"$ssh" "cat $R/logs/times.txt; cat $R/done"
		"$ssh" "grep -qx OK $R/done" || { "$ssh" "tail -n 60 \$(ls -t $R/logs/*.log | head -1)"; exit 1; }
		;;
	test)
		SCP=1 "$ssh" -q "$out/test-on-vm.sh" "vm:$R/test-on-vm.sh"
		# Not a pipe into tee: sh has no pipefail, so the status would be tee's.
		status=0
		"$ssh" "sh $R/test-on-vm.sh" > "$out/test.log" 2>&1 || status=$?
		cat "$out/test.log"
		echo "test exit status: $status"
		[ "$status" -eq 0 ] || exit 1
		;;
	fetch)
		SCP=1 "$ssh" -q -r "vm:$R/logs" "$out/"
		# The cross-built SDK in the same form, for comparison.
		(cd "$root/build/haiku-arm64-sdk/usr/lib/swift" &&
			find . \( -type f -o -type l \) -exec stat -f '%z %N' {} + | sort -k2 > "$out/cross-manifest.txt" &&
			for f in haiku/*.so; do
				echo "== $f"
				"$root/build/host-llvm/bin/llvm-readelf" -d "$f" |
					grep -E 'NEEDED|SONAME|RUNPATH' | sed 's/^ *0x[0-9a-f]* //'
			done > "$out/cross-dynamic.txt")
		# path native=<size> cross=<size> diff=<native - cross> for the files in both, then
		# the files only in the native SDK and the C++ interop ones only in the cross SDK (Foundation
		# is not rebuilt natively).
		awk 'NR == FNR { n[$2] = $1; next }
			$2 in n { print $2, "native=" n[$2], "cross=" $1, "diff=" n[$2] - $1; delete n[$2]; next }
			/Cxx|cxxshim|libstdcxx|apinotes/ { print $2, "cross only" }
			END { for (f in n) print f, "native only" }' \
			"$out/logs/manifest.txt" "$out/cross-manifest.txt" | sort > "$out/cross-size-diff.txt"
		;;
	clean) "$ssh" "rm -rf $R" ;;
	*) echo "unknown step $step" >&2; exit 1 ;;
	esac
done
