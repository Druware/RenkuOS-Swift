# 05 - Status of the Swift port, as of 2026-11-25

Researcher notes for the project owner. Everything here was read from the repo, its scripts, tests, build logs and commit messages, the RenkuOS `Source` branches and the `RenkuOSPorts-swift` recipe; nothing was built, run or changed to write it. Paths are relative to `/Users/arsatori/Sources/local/RenkuOS/RenkuOS-Swift` unless absolute. The repo has no README at its top level (only `.gitignore`, the clones, `scripts/`, `tests/`, `patches/`, `notes/`), so this note and the script header comments are the usage documentation.

## 1. Summary

What works today:

- **Cross SDK on the Mac.** Xcode's Swift 6.4.0 cross-compiles Swift 6.4.3 sources for `aarch64-unknown-haiku`: the stdlib, `_Concurrency` on libdispatch, the Dispatch overlay, swift-foundation (`FoundationEssentials`, `FoundationInternationalization`) and swift-corelibs-foundation (Foundation, FoundationXML, FoundationNetworking). Programs are built with `scripts/swiftc-haiku.sh` and run on the RenkuOS-build VM.
- **A native toolchain on RenkuOS arm64.** LLVM 21 with clang and lld, `swift-frontend` with swift-syntax (Swift in Swift), the stdlib macro plugins, the FoundationMacros plugin (so `#Predicate` and `#Expression` work on the device), and swift-driver as `swiftc` and `swift`. `tests/native-swift` compiles, links and runs hello, the stdlib smoke test (also `-O`), Dispatch, async/await with actors (also `-O`), Foundation, a two-file library, two modules through `-I`/`-L`, `-j4 -incremental` and the macro cases on the build VM, per the commit messages of phases 4d to 4f (14 cases at 4e).
- **Packaged.** `build/swift-6.4.3-aarch64-unknown-haiku.tar.xz` (204,984,104 bytes) and `build/swift_lang_bin-6.4.3-1-arm64.hpkg` (331,235,784 bytes), with C++ interop (8af8d8a), built by HaikuPorter on RenkuOS-build from the recipe on RenkuOSPorts branch `dev-lang/swift_lang_bin`. HaikuPorter takes the OS floor from the build host, so the hpkg requires `haiku` and `haiku_devel >= r1~beta6_hrev60072_922`. A build of the same package on RenkuOS-swift-test, which required `_1146_dirty`, is kept as `build/swift_lang_bin-6.4.3-1-arm64.hpkg.bak-1146`. The pre-interop tarball and hpkg are kept as `build/*.bak-pre-interop`. The extracted package compiled and ran hello, async, Foundation and `#Predicate` programs through its `bin` symlinks (commit 4c31c0b).

Main limits:

- Everything depends on **workarounds for two loader limitations** (TLS descriptors, lld's segment layout) until the OS branches in section 4 are deployed: programs use emulated TLS and link with `--no-rosegment -z norelro`.
- The toolchain is **cross-built on a Mac and shipped as a binary**. RenkuOS now rebuilds libdispatch, the stdlib and the Dispatch overlay natively with it (section 7), but the compiler itself (LLVM, swift-frontend, swift-driver) is not rebuilt there.
- The OS-side fixes are **local commits only**: none is pushed, none is on a shared VM, and they are all validated together on the test VM (section 8).
- Some libdispatch features are stubbed (signal sources) and performance of cross-thread wake-ups is poor on virtualised hardware (section 4).

## 2. How to use it

### 2.1 Prerequisites

Mac with Xcode (the cross builds use Xcode's clang and its Swift 6.4.0), python3, make, Docker Desktop, and the pristine 6.4.3 clones next to `scripts/`. `scripts/extract-sysroot.sh` needs the Docker image `renkuos-cross-compiler:arm64-master-native` and the local arm64 package repo at `../build-arm64/build-vm/repo/packages`. The tests need the RenkuOS-build VM up (`../RenkuOS-on-Parallels/build-vm/vm-up.sh`). Free disk stated by the scripts: 50 GiB for `build-host-tools.sh`, 40 GiB for the stdlib, 60 GiB for LLVM, about 2 GiB for packaging; the self-host test needs about 15 GiB on the VM. At the time of writing the Mac has 93 GiB free of 1.8 TiB (95% used).

### 2.2 Rebuild from scratch

1. `scripts/apply-patches.sh` applies `patches/<repo>.patch` to each clone; idempotent, refuses a clone at another commit.
2. `scripts/build-all.sh` builds the SDK in `build/haiku-arm64-sdk/usr`: `build-host-tools`, `extract-sysroot`, `build-libdispatch-haiku` (C libraries), `build-stdlib-haiku`, `build-libdispatch-haiku` again (Dispatch overlay and install), `build-foundation-haiku`, `build-corelibs-foundation-haiku`. Each script reuses what is in `build/`; stops at the first failure.
3. `scripts/build-toolchain-all.sh` builds the RenkuOS-hosted toolchain in `build/haiku-arm64-toolchain/usr` and packages it: `build-llvm-haiku`, `build-swift-compiler-haiku`, `build-foundation-macros-haiku`, `build-swift-driver-haiku` (must run after the compiler), then `package-toolchain-haiku`. It refuses to start without the SDK from step 2.
4. `scripts/package-toolchain-haiku.sh` prints the sizes and the SHA-256 of the tarball. It checks that nothing in the package is Mach-O and that every library the package needs but does not contain is one the recipe requires (`system_libs` in the script and `REQUIRES` in the recipe change together).

After a reboot the sysroot image needs `hdiutil attach -nobrowse -mountpoint sysroot/haiku-arm64 sysroot.sparseimage`.

### 2.3 Cross-compile a program on the Mac

`scripts/swiftc-haiku.sh hello.swift -o hello` passes the target, sysroot, resource dir, LLD and the loader workarounds to Xcode's `swiftc` and prints the full command. `import Dispatch` and Foundation need no further flags. Programs find the Swift libraries at run time in `lib/` next to the executable (the loader's default `%A/lib`), so copy the SDK libraries there.

### 2.4 Run the tests

Each `tests/<name>/run.sh [case...]` builds or copies to the VM, runs there, prints status and output, exits 0 only if every case passes, and leaves nothing on the VM.

| Runner | Covers | Needs |
|---|---|---|
| `tls-probe` | C TLS probes (the loader limitation) | sysroot, host-llvm |
| `swift-hello` | stdlib, errno, `Synchronization`, async main; also checks for TLS relocations | stdlib, libdispatch |
| `dispatch` | libdispatch C tests plus `haiku_stress` (heavy, run on an idle VM) | libdispatch |
| `concurrency` | TaskGroup on several threads, actors, `Task.sleep`, `@MainActor`, Dispatch overlay | stdlib, libdispatch |
| `foundation` | swift-foundation: Codable, Data, files, dates, number formats, `#Predicate` | foundation build |
| `corelibs-foundation` | NSString and friends, run loops, `Process`, formatters, XML, `URLSession` against a local server | corelibs build |
| `native-clang` | the on-device clang: C, C++ exceptions, threads, TLS, one real LLVM compile | `build-llvm-haiku` |
| `native-swift` | the on-device swiftc and swift-driver (cases listed above), fails on fallback to the legacy driver | compiler and driver builds |
| `cxx-interop` | Swift/C++ interop both ways: C++ types and templates, `std::string`, `std::vector`, `std::optional`, `std::expected`, a `SWIFT_SHARED_REFERENCE` type, Swift called from a C++ `main` through the generated header, C++ exceptions, `thread_local` and `std::call_once`; takes `HAIKU_TLS=native` | stdlib, libdispatch |
| `webkit-probe` | what WebKit's CMake needs on RenkuOS, against the installed package: `-print-target-info`, `-typecheck`, the generated header with min-access internal, `-driver-batch-count`, WebKit's shared Swift flags, a `C CXX Swift` CMake project that reconstructs WebKit's Swift/C++ interop detection, and `mixed`: a C++ library, a static Swift library that imports it through its own module map and VFS overlay, and a C++ program that calls Swift through the generated header (`mixed-native`, the same with native TLS, is opt-in) | the `swift_lang_bin` package, cmake and ninja on the VM |
| `gui-hello` | a Be API "Hello, World!" window written in Swift through C++ interop and linked with `-lbe`: cross-compiles, runs in the VM's desktop, takes a screenshot (`build/gui-hello/gui-hello.png`), quits it with `hey`; run as `VM=RenkuOS-swift-test tests/gui-hello/run.sh` | stdlib, libdispatch, a VM with a desktop |
| `dispatch-perf` | microbenchmarks, not a pass/fail test (section 4) | see its `build.sh`, `run-vm.sh`, `run-qemu.sh` headers |

### 2.5 Install on RenkuOS

- **hpkg:** copy `build/swift_lang_bin-6.4.3-1-arm64.hpkg` to the machine and install it with the package manager (for example `pkgman install` on the file, or place it in `/boot/system/packages`). Its `REQUIRES` pull in haiku_devel, gcc, libcurl, libexecinfo, libgcc_s, libncursesw, libstdc++, libxml2, libz and libzstd. The toolchain installs to `develop/tools/swift`; only the Swift commands are linked into `bin`; the recipe `CONFLICTS` with `swift_lang`. The install was tested with `pkgman install -y` on the file on RenkuOS-swift-test (section 8). The recipe requires `haiku_devel` and `gcc` (RenkuOSPorts-swift 0d352a04c) and links the toolchain's `include/swift` into `develop/headers`, so C++ headers find `<swift/bridging>` without `-I` (299422091). The current hpkg is installed on RenkuOS-swift-test.
- **tarball:** extract `swift-6.4.3-aarch64-unknown-haiku.tar.xz` anywhere; it has one top-level directory and is relocatable (each tool finds the rest through its own path). `bin/swiftc` is swift-driver; clang, clang++ and ld.lld are in the same `bin`.
- **Rebuilding the hpkg** from the tarball: put the tarball in the port's `download/` with a `.uri` file as the recipe's comment describes, then run HaikuPorter on `dev-lang/swift_lang_bin`.

## 3. Shortcut ledger (known limitations)

Each is a `shortcut:` comment in the source. "Removed by" is what the comment itself names.

| Where | Limitation | Removed by |
|---|---|---|
| `scripts/haiku-arm64-flags.sh`, `patches/llvm-project.patch` | `runtime_loader` rejects `R_AARCH64_TLSDESC`, so C, C++ and Swift (through `-Xcc`) use emulated TLS | branch `arm64/loader-tlsdesc` deployed; `HAIKU_TLS=native` already builds an SDK without it for the test VM (section 8) |
| same, `patches/llvm-project.patch` | `runtime_loader` rejects lld's four PT_LOADs; `--no-rosegment -z norelro` is used | the same branch (commit "accept lld's default segment layout") |
| `scripts/haiku-emutls-once.cpp`, `patches/swift-foundation-icu.patch` | `std::call_once` breaks under emulated TLS (libstdc++ has native `__once_call`); a helper object and `pthread_once` stand in | going native TLS; the `HAIKU_TLS=native` SDK already leaves the ICU stand-in out |
| `scripts/swiftc-haiku.sh`, `build-stdlib-haiku.sh` | Xcode's compiler imports `_Concurrency` and injects `glibc.modulemap` only for other OSes; done by flag and a VFS overlay; swift-autolink-extract, `ar` and `swiftrt.o` are symlinked into place | a host compiler built from `swift/` with Haiku support (the native one has it) |
| `scripts/build-libdispatch-haiku.sh`, selfhost script | clang's Haiku driver adds GCC's builtin headers whose `stdatomic.h` rejects `_Atomic` pointers; wrapper header | a clang driver fix (`Haiku.cpp`) |
| `scripts/build-libdispatch-haiku.sh` | CMake's Swift compiler check is skipped on a fresh tree | none needed after the first pass |
| `scripts/build-stdlib-haiku.sh` | Haiku's `__END_DECLS` was `};` | branch `fix/swift-posix-compat` (commit "drop the stray semicolon") |
| `scripts/build-swift-compiler-haiku.sh`, `scripts/libstdcxx-vfs.sh`, `scripts/swiftc-haiku.sh` | libstdc++ module map is injected through a VFS overlay with a private module cache (for the compiler build, the stdlib's C++ overlays and, with interop on, every `swiftc-haiku.sh` compile, which also adds `-lswiftCxxStdlib`); localization, serialize-diagnostics and compatibility-symbols tools are stubs (no `-localization-path` support) | a compiler built by our own compiler; building the stubbed tools for Haiku |
| `patches/swift.patch` | `uuid_generate_time` is random, no libuuid | libuuid on Haiku |
| `patches/swift-corelibs-libdispatch.patch` | no signalfd, so dispatch signal sources never fire; no futex, so address waiters use 64 hashed condition variables; an atexit flag avoids a crash from `exit()` running key destructors | a self-pipe signal handler; a native compare-and-wait; branch `fix/swift-posix-compat` (commit "do not run key destructors from exit()") |
| `patches/swift-corelibs-foundation.patch` | mount points assumed to be `/` and its entries | revisit if volumes are ever mounted deeper |
| `scripts/package-toolchain-haiku.sh` | the package is a binary of a Mac-cross-built toolchain | a native-build recipe once the toolchain can build itself |
| the recipe | `LICENSE="Apache v2"` only, because the `haiku` package ships no "Apache v2 with LLVM Exception" license | haiku shipping that license |
| the recipe | `SOURCE_URI` is a placeholder (nothing is served at that GitHub URL); the tarball goes into `download/` by hand | publishing the tarball and editing `SOURCE_URI` |
| `scripts/selfhost-stdlib-on-renkuos.sh`, `tests/webkit-probe/cases.sh` | CMake counts 0 CPUs on Haiku: the self-host hard-codes `-j 8`, because `-j 0` is rejected, and the probe sets `CMAKE_Swift_NUM_THREADS`, also for try_compile through `CMAKE_TRY_COMPILE_PLATFORM_VARIABLES`, because swiftc rejects `-j 0`; a fake zlib include dir | CMake CPU detection on Haiku; `devel:libz` in a recipe |
| `tests/swift-hello` etc. | the `-tools-directory` and `-sdk` layout is not a real Swift SDK bundle | an SDK bundle layout |

Separately, `swift-tools-support-core` leaves `SIGKILLTHR` out of its spawn sigdefault set (commit 1a86c14), which the `fix/swift-posix-compat` libroot change makes unnecessary.

## 4. OS changes found by the port

All branches are in `/Users/arsatori/Sources/local/RenkuOS/Source`, based on `stable/arm64`, each commit message carries the test notes. `origin` is RenkuOS/Source and `fork` is DruSatori/Source. None is pushed; none is deployed on a shared VM. `test/swift-integration` is a local merge of the branches for testing. At f247851bc6 it held 8 branches, and that build is what the test VM RenkuOS-swift-test runs (section 8). Its head is now d0f066ef84, which adds `fix/exit-no-flush`; that head has not been built as an image or deployed.

| Branch | Fixes | Tested | Measured effect | State |
|---|---|---|---|---|
| `arm64/loader-tlsdesc` (2 commits) | `runtime_loader` rejected lld's default four PT_LOADs ("Could not map image: Bad data"), and rejected `R_AARCH64_TLSDESC`, which LLVM uses for all dynamic TLS on AArch64 | QEMU/hvf probes: TLS in executable and shared library, four threads, dlopen with threads running, dlclose, register preservation; desktop and gcc-built servers still start | removes the need for `-femulated-tls` and the layout flags | committed locally, not pushed, not deployed |
| `arm64/user-tbi` (1 commit) | sets `TCR_EL1.TBI0` so user pointers may carry a tag in bits 56-63; fault handler strips the tag | QEMU/hvf, 4 CPUs: tagged loads and stores to heap, stack, globals, mmap and COW pages after fork; tagged syscall buffers give `B_BAD_ADDRESS` | hardening; the commit says no current Swift or clang code needs it | committed locally, not pushed, not deployed |
| `fix/swift-posix-compat` (4 commits) | `posix_spawn` with `SETSIGDEF` and a full set failed with EINVAL (TSC and llbuild); `__END_DECLS` stray semicolon; `exit()` ran key destructors (libdispatch crash); `issetugid()` always returned 1 | `posix_spawn_sigdef_test` added; the others per commit text | spawn no longer fails; no workaround needed in TSC and the libdispatch atexit flag | committed locally, not pushed, not deployed |
| `perf/libroot-malloc-adaptive` (1 commit) | heap mutexes now adaptive and spin up to 50 us while the holder runs; before, every contended hand-off slept | QEMU/hvf, 4 vCPUs, best of 5; 60 s cross-thread malloc/free stress with forks, 0 bad blocks | `malloc_xthread` 45.8 us to 0.10 us and 48.5 us to 0.07 us per pair; libdispatch `async_serial` 45.7 us to 0.11 us | committed locally, not pushed, not deployed |
| `perf/arm64-idle-poll` | EXPERIMENT, "not for merge": `idle_poll <us>` kernel setting polls for work before halting an idle CPU and skips the reschedule ICI | QEMU/hvf, 4 vCPUs, best of 5, same image | at idle_poll 50: `sem_pingpong` 54.9 to 4.1 us, `cond_pingpong` 51.2 to 3.1 us, `sem_wake_latency` 15.7 to 1.3 us, `async_serial` 48.8 to 3.1 us; idle desktop host CPU unchanged (10.9% vs 10.8%) | committed locally; open points in the commit: not clamped, interrupts wait up to the poll time, a barrier added to `enqueue()` on every architecture, untested on Parallels, x86 and hardware |
| `fix/vfork-heap-safe` (1 commit, 1ceb10de7e, off `stable/arm64` 5ab4dd4ff3, worktree `Source-vfork-heap`) | the swift-driver fork hang; see the details below | QEMU/hvf, 4 vCPUs; new test `posix_spawn_threads_test` | test failed 23 of 23 runs unfixed, passed 15 of 15 fixed; a 32-file `swiftc -j 8` build loop hung 6 of 30 builds unfixed and 0 of 20 fixed; spawn cost unchanged | committed locally, not pushed, not deployed; merged into `test/swift-integration` as 7b6d692c8b; verified on Parallels as well: on RenkuOS-swift-test (4 vCPUs, same VM, `idle_poll` 0 both sides) `posix_spawn_threads_test` failed 5 of 5 before and passed 5 of 5 after, and the overlay fork-hang repro at `-j 8` hung 8 of 100 runs before and 0 of 100 after (at `-j 1`, 0 of 10 on both sides); the hang rate varies by batch (one batch of 20 unfixed runs had 0 hangs), which is why 100 runs were used |
| `fix/posix-spawn-eintr` (0fc6b0e72b, off `stable/arm64` 5ab4dd4ff3, worktree `Source-spawn-eintr`) | the `posix_spawn()` parent's read of the child's exec status did not retry on EINTR, so a signal handler without SA_RESTART made it return 0 and lose the exec error (the child then exited 127) | new `posix_spawn_eintr_test`: 2000 spawns of a missing file while SIGALRM fires every 200 us, every call must return ENOENT; QEMU | failed 18 of 18 runs unfixed (over 1000 of the 2000 spawns returned 0 in each), passed 21 of 21 fixed | committed locally, not pushed |
| `fix/fork-env-lock` (2837eef138, on top of `fix/vfork-heap-safe`, worktree `Source-fork-env`) | `fork()` never took the env lock in the parent; `setenv()` frees the old string before allocating the new one, and that allocation can block on the heap lock `fork()` holds, so a child forked then got an `environ` pointing at freed memory. `fork()` now takes the env lock after the prepare hooks and before the heap locks, and the now-redundant atfork hook is removed | new `fork_environ_test`: 2000 forks while 4 threads set, replace and unset 64 variables each, each child walks `environ` and calls `clearenv()`; QEMU; a `pthread_atfork` probe whose handlers call `setenv` and `getenv` ran 100 forks with no deadlock | failed 18 of 18 runs unfixed (36 to 68 children per run hit a double free), passed 21 of 21 fixed | committed locally, not pushed |
| `fix/exit-no-flush` (b78ffbdc67, off `stable/arm64` 5ab4dd4ff3, worktree `Source-exit-flush`) | `_exit()` and `_Exit()` flushed stdio, which POSIX forbids, so a fork child ending with `_exit()` (the `posix_spawn()` and `popen()` children after a failed exec) wrote the parent's unflushed buffers a second time; the flush is now kept only for BeOS-ABI binaries (`__HAIKU_BEOS_COMPATIBLE`, as in `create_area()`) | new `exit_stdio_test` (a buffered marker, a fork, the child ends with `_exit`, `_Exit` or `exit` as the control); on RenkuOS-swift-test with the fixed libroot loaded through `LIBRARY_PATH` (`listimage` checked) | failed 3 of 3 with the installed libroot and with the unpatched build libroot loaded the same way, passed 3 of 3 fixed; `posix_spawn_threads_test`, `posix_spawn_eintr_test` and `fork_environ_test` pass with it; the BeOS branch is only compile-checked | committed locally, not pushed; merged into `test/swift-integration` as d0f066ef84 |
| `fix/arm64-timer-no-lock-vector` (e7ff6349de, off `origin/main`, worktree `Source-fix-timer-lock`; from the session that investigated RenkuOS-build's panic) | RenkuOS-build panicked with `acquire_spinlock` timing out on `sVectors[27].vector_lock`, the per-CPU arm64 virtual timer. `arch_init_timer()` installed it without `B_NO_LOCK_VECTOR`, so every CPU's tick shares one lock with interrupts off, and a CPU stalled in a timer callback makes the others spin until panic. x86 already sets the flag. | Stress runs on RenkuOS-dbg did not reproduce the panic on the stock kernel. With the fix, one run hung on a busy vnode, cause not found, and one run was clean. The user cancelled the longer stock-kernel comparison. | likely needs the host overloaded to trigger | committed locally, not pushed |
| `fix/guarded-heap-usable-size` (ecd5126aa9, off `origin/main`, worktree `Source-fix-guarded-heap`) | libroot_debug's guarded heap left `get_allocation_info` NULL, so under `MALLOC_DEBUG=g` `malloc_usable_size()` jumped to 0 and crashed every Swift program. The default allocator's `malloc_usable_size(NULL)` also stopped in the debugger. | new `malloc_usable_size_test`, before and after, on arm64 (RenkuOS-swift-test) and x86_64 (haiku780). Under the guarded heap, `swift-build --version` and a Swift program ran after the fix. | | committed locally, not pushed |
| `fix/exec-from-any-thread` (46eb80743d, off `origin/main`, worktree `Source-fix-exec`) | exec from a thread other than the main thread failed with `B_NOT_ALLOWED`, which is why SwiftPM's `swift run` needs a spawn workaround. Such a thread now hands its exec, with its signal mask, to the main thread through `SIGKILLTHR`, keeping team ID = main thread ID. The team_arg is built before threads are killed, and the restart flags are cleared on exec. | new `exec_from_thread_test`: 3 non-main cases failed (EPERM) before, and 45/45 cases passed 3 times after, on the integration base deployed to RenkuOS-swift-test. The libroot regression tests, the desktop and servers, and the Swift suites including swiftpm all pass. | lets SwiftPM drop its `safeExec` spawn workaround once it ships | committed locally, not pushed; arm64 only, not tested on x86_64 |

#### `fix/vfork-heap-safe` details

- **Cause:** `vfork()` in libroot was a bare `_kern_fork()`. `posix_spawn()` uses it whenever file actions or attribute flags are set, and swift-driver sets both. The child's `exec*()` calls malloc (`__flatten_process_args`), and `posix_spawnp()` calls `getenv()` through the PATH lookup. A heap mutex or the env lock held by another thread at the fork stayed locked, with no owner, in the child.
- **Why the stuck child spun at 100% CPU:** a forked thread starts with signals deferred and the internal continue signal pending. Bare `vfork()` never called `undefer_signals()`, so every interruptible wait returned `B_INTERRUPTED` at once and was retried forever.
- **Fix:** `vfork()` now defers signals, takes the env lock and then the heap locks (the order `setenv()` uses), and releases or re-creates them after `_kern_fork()`, as `fork()` does, but without user atfork hooks, loader re-init or the fork lock.
- **Evidence:** in the 32-file `swiftc -j 8` loop, the unfixed hangs were 1 of 10 and 5 of 20 across two boots, and the fixed build hung 0 of 20. The 8-file loop was 10 of 10 ok both with and without the fix. Spawn cost with no other threads is about 1.4 to 1.6 ms per spawn, with and without the fix.
- **Conflict:** it conflicts with the existing branch `fix/vfork-thread-id` (fc94cbee9b) in `vfork()`; the resolution is to put that branch's two ID-refresh lines at the top of the child branch.

### Dispatch performance diagnosis

Source: commit ab41d00 (`tests/dispatch-perf`) and the raw output in `build/dispatch-perf/`. The slow libdispatch paths (for example `group_notify` at 210 to 230 us per operation in `build/dispatch-perf/qemu-run*.txt`) were chased with microbenchmarks of the primitives underneath.

- Emulated TLS costs 0.4% of the slow `dispatch_group` loop, and native TLS is no faster at the dispatch level (a single access measures 21.7 to 24.2 ns emulated against 13.1 to 13.8 ns native in the same files, which is too small to matter against tens of microseconds).
- A futex is not justified: it would save at most a few microseconds per blocking wait.
- The real costs were cross-CPU thread wake-ups (10 to 15 us each, 2 to 6 us on one CPU) and libroot's non-adaptive heap mutexes, which make a cross-thread `free()` sleep (24 us in the commit text; 0.3 us with malloc spin-serialised). The malloc branch is the fix for the second; idle-poll is the experiment for the first.

## 5. Open items

- **`/bin/profile` is broken on arm64.** It attributes every sample to the commpage: `build/dispatch-perf/profile-group_notify-emu.txt` shows 513 of 513 ticks as `commpage`, "no functions were hit". The profiles in `build/dispatch-perf/` are therefore not usable for attribution, which is why the diagnosis above used microbenchmarks.
- **Intermittent hang at program start, seen only under QEMU.** Not described in any file I read; the orchestrator brief is the source. `build/dispatch-perf/qemu-run2.txt` has two `HUNG after 300s: ./bench_dispatch` entries, which may be the same or a different symptom; I could not tell.
- **Pre-existing intermittent libdispatch hang in `group_notify`**, reported as 2 of about 14 QEMU boots on images without the malloc change (the brief's figure; the two hung `bench_dispatch` runs in `qemu-run2.txt` are consistent with it but I did not count boots). Whether the malloc change removes it is not established.
- **swift-driver fork hang on RenkuOS:** cause found and fixed on branch `fix/vfork-heap-safe` (section 4), verified on QEMU and on Parallels. The Dispatch overlay's `-j 8 -num-threads 8` compile hung in 5 of 10 runs at `-j 8` and 0 at `-j 1` (`build/selfhost/fork-hang-repro.log`, commit 96ae3e2), and in both self-host runs it needed a manual kill and retry (section 7); those runs predate the fix.
- **Two adjacent bugs found during that work are fixed** on `fix/posix-spawn-eintr` and `fix/fork-env-lock` (section 4). Two minor hazards the fix agents found are not fixed:
  - When exec fails, `spawn_using_fork` reaps the child only with `waitpid(..., WNOHANG)`, so a child that has not exited yet is left as a zombie.
  - `fork()` called from a signal handler can deadlock if the interrupted thread holds the env lock. The heap locks already carried this risk.
- **A TLSDESC read costs about 11 ns more than a plain call** in the native-TLS SDK (section 8), which suggests the loader branch resolves every TLSDESC dynamically, even for libraries loaded at startup. A static-offset resolver would recover most of the rest. Not checked in the loader source.
- **`dispatch_group` is slow** (`group_notify` about 210 to 230 us, `group_wait` about 18 us in the QEMU runs), bounded by the wake-up costs above.
- **No native-build recipe yet.** The package is a Mac-built binary; a recipe that builds the toolchain on RenkuOS is for later and depends on the self-host work.
- Dispatch signal sources do not fire (no signalfd); address waiters use hashed condition variables (ledger above).
- `build/dispatch-perf/` holds many experiment trees (`emu-spin10` to `emu-spin200` and others) that are build output, not deliverables.
- **Idle VM host CPU at 57 to 59% in a separate state**, seen with both `idle_poll` settings on the Parallels test VM, while the guest's virtio_gpu update thread was busy. Not investigated.

## 6. Decisions that are the owner's

- **Merging and deploying the OS branches** to your systems, and the order: the loader branch removes the emulated-TLS workarounds; the malloc branch is the largest measured gain; `perf/arm64-idle-poll` is explicitly an experiment, not for merge.
- **Pushing:** decided on 2026-11-25: the OS branches go to `origin` (RenkuOS/Source) as pull requests against `main`, each under 1000 reviewable lines (RenkuOS's AGENTS.md also asks for a splitting plan above 1000 and an `Assisted-by:` trailer, which the commits do not have yet). Nothing has been pushed. The RenkuOS-Swift repo's own commits (ab41d00 and earlier) are local too as far as I can see; I did not check its remotes. The recipe is committed on the local branch `dev-lang/swift_lang_bin` of RenkuOSPorts-swift (commit 76d7d6bb2) with a clean tree. **PR state, 2026-11-25:** ten PRs are prepared as local branches cut from `origin/main` (0ba2ede5de) in `/Users/arsatori/Sources/local/RenkuOS/Source`: `pr/end-decls-semicolon`, `pr/exit-no-flush`, `pr/spawn-setsigdef`, `pr/spawn-eintr`, `pr/fork-env-lock` (one PR with `pr/vfork-heap-safe`'s commit), `pr/exit-key-destructors`, `pr/issetugid-taint`, `pr/loader-layout` and `pr/loader-tlsdesc`. Every commit has `Signed-off-by` and `Assisted-by`. An independent review's blocker and should-fixes are addressed. Each branch builds on main for arm64. The integration build with all of them (`test/swift-integration` 821fa68e71) passes the full test run on RenkuOS-swift-test, which now runs it. Description drafts are in `build/pr-drafts/` (git-ignored); you are editing them before anything is pushed. Opened on 2026-11-25 as draft PRs from the user's fork (DruSatori/Source, `fix/…` branches; the user's account cannot push to RenkuOS/Source): RenkuOS/Source #669 end-decls-semicolon, #670 exit-no-flush, #671 posix-spawn-setsigdef, #672 posix-spawn-eintr, #673 fork/vfork env and heap locks, #674 exit-key-destructors, #675 issetugid-taint, #676 loader lld segment layout and #677 loader arm64 TLSDESC. Decided on 2026-11-25: all the OS PRs are held until they can be tested on x86_64. x86_64 testing, the same day, on the user's real x86_64 machine `haiku780` (AMD Ryzen 9 8945HS, 16 threads, RenkuOS hrev60072+1188). Every branch builds for x86_64 from main with no warnings in changed files. Each libroot or libbsd PR's test passes 3 of 3 on the PR library and fails 3 of 3 on main's, loaded through `LIBRARY_PATH` with `listimage` proof. All 8 tests pass 3 of 3 together. A survey of 1393 ELF files under both segment-gap rules shows no change in acceptance. The `pr/loader-layout` loader was also booted on haiku780, as +1188 with only `runtime_loader` replaced. The desktop and servers came up, and lld binaries with 2 MiB pages, which main's loader rejects, loaded. The user restores the 1188-1 packages. On x86_64, `pr/malloc-adaptive` as committed is much faster than main, including with more threads than CPUs: for example 12 against 2000 ns for 2-thread lockbench. It is still held for its syscall-per-spin issue. The logs are in this session's scratchpad `x64/`. Held: `pr/malloc-adaptive`, because its review fix to use the userspace clock measured slower and it needs a backoff redesign (an uncommitted thread-count option in `tests/dispatch-perf/lockbench.c` is for that work), and `pr/arm64-user-tbi`, which nothing needs yet.
- **Hosting the tarball.** The recipe's `SOURCE_URI` points at `https://github.com/RenkuOS/RenkuOS-Swift/releases/download/swift-6.4.3-RELEASE/swift-6.4.3-aarch64-unknown-haiku.tar.xz`, which does not exist. The tarball SHA-256 in the recipe, `a19200fe1d864661b6c856ac29397d8faa501764fc62f06822adcd887efb4f8d`, matches the file in `build/` (checked with `shasum -a 256`). The hpkg SHA-256 is `b6791a34a33ec1aa9e48d07f3fd332ab2ac2e274a8a08477989122fe54bf003f`. If the tarball is rebuilt the checksum changes.
- **Restarting Docker Desktop** to release a held sysroot image: `sysroot.sparseimage` is currently mounted at `sysroot/haiku-arm64` (`mount` shows it). I did not find what holds it; `scripts/extract-sysroot.sh` ejects it and says to see `lsof +f -- <mountpoint>` if it cannot.
- **Deleting leftover Docker volumes** (sizes from `docker system df -v`, 0 links, so no container uses them):

| Volume | Size |
|---|---|
| `renkuos-loader-tlsdesc` | 3.989 GB |
| `renkuos-user-tbi` | 4.709 GB |
| `renkuos-swift-posix` | 4.71 GB |
| `renkuos-os-perf` | 3.273 GB |

  About 16.7 GB in total. `tests/dispatch-perf/run-qemu.sh` reads `renkuos-user-tbi` (read-only) to build its boot job, so do not delete that one if you want to rerun the QEMU benchmarks. Other `renkuos-*` volumes exist (`renkuos-arm64-build`, `renkuos-build-vm-src` and others); I left them alone.
- **`_exit()` stdio flush:** decided on 2026-11-25: POSIX behaviour, keeping the flush only for BeOS-ABI binaries. Done on `fix/exit-no-flush` (section 4).
- **Recipe `REQUIRES` for linking:** decided on 2026-11-25: the recipe lists `haiku_devel` (`crti.o`, `start_dyn.o`, `init_term_dyn.o`) and `gcc` (`crtbeginS.o`), RenkuOSPorts-swift commit 0d352a04c.
- **License field:** keep `Apache v2` or wait for the haiku package to ship the exception license (ledger).

## 7. Self-host: stdlib rebuilt natively on RenkuOS

Source: commit 96ae3e2, the header of `scripts/selfhost-stdlib-on-renkuos.sh`, and `build/selfhost/` (`logs/times.txt`, `logs-run1/times.txt`, `logs/sizes.txt`, `size-diff.txt`, `test.log`, `run2-test.log`, `logs-run1/test.log`, `fork-hang-repro.log`).

**What was rebuilt.** On the RenkuOS-build VM (8 vCPUs, `-j8`), with the RenkuOS-hosted toolchain's clang, swiftc and lld plus CMake and ninja: libdispatch's C library and BlocksRuntime; the stdlib module set (Core, SwiftOnoneSupport, Glibc, `_StringProcessing`, RegexBuilder, Synchronization, `_Concurrency` on the dispatch executor, Observation); and the Dispatch overlay with libdispatch's install. The script runs on the Mac and drives the VM over `ssh.sh`; it is committed in 96ae3e2.

**Times** (seconds, from `times.txt`):

| Step | Run 1 (`logs-run1`) | Run 2 (`logs`) |
|---|---|---|
| libdispatch configure | 20 | 20 |
| libdispatch C build | 7 | 6 |
| stdlib configure | 12 | 13 |
| stdlib build | 355 | 327 |
| stdlib install | 2 | 1 |
| overlay | failed (0 s, then 243 s on a retry that was killed), then succeeded in 3 | failed after 62 (killed), then succeeded in 3 |

The commit message gives "about 330 s" for the stdlib build.

**Tests.** Both clean runs passed: 10 programs (`tests/swift-hello` and `tests/concurrency`) compiled with the native swiftc and `-resource-dir` pointing at the native SDK, and `strace` shows each loaded the native `libswiftCore.so`. The Foundation combination (`tests/native-swift/foundation.swift` against the native stdlib plus the cross-built Foundation) printed PASS in both runs (`test.log`, `run2-test.log`, `logs-run1/test.log` each contain it). Caveat (from the self-host agent's report; no file I read says it): the Dispatch overlay is not a library-evolution build.

**Native SDK against the cross SDK.** Per the commit message: the same modules, NEEDED, SONAME and RUNPATH, except that the cross-built `libswiftDispatch.so` has an extra `libswift_Builtin_float` NEEDED; no TLS relocations; sizes within 0.1%. `size-diff.txt` shows module file differences of a few tens of bytes, `Swift.swiftinterface` larger by 35,322 bytes native (2,429,686 against 2,394,364), and `libswift_Concurrency.so` 1,824 bytes larger native. The native SDK tree is 96M on the VM.

**Native-only settings.** What the script adds or changes compared with the cross scripts, from its comments:

1. Libdispatch: `-DCMAKE_Swift_NUM_THREADS=8` and `-j8`, because CMake counts 0 logical cores on Haiku and its Ninja Swift rule would pass `swiftc` "-j 0", which it rejects (also a ledger item). Removed by CMake counting CPUs on Haiku.
2. Libdispatch: a wrapper `stdatomic.h` in `-isystem`, because the native clang's Haiku driver also puts GCC's `develop/headers/gcc/include` on the path, as in the cross build. Removed by the clang driver fix.
3. Stdlib: `-DLLVM_DIR` at the toolchain's installed LLVM package plus a hand-given `-DLLVM_BUILD_LIBRARY_DIR`, because the cross build uses a build tree and swift's standalone config requires that variable, which only a build tree's `LLVMConfig` sets.
4. Stdlib: `-DZLIB_LIBRARY` at the system libz and `-DZLIB_INCLUDE_DIR` at an empty directory, because that LLVM was built with zlib so swift's CMake demands it though the stdlib never uses it, and the VM has libz but not the zlib headers. A recipe would require `devel:libz`.

Dropped relative to the cross build, per the header: sysroot, target and linker flags (the native clang defaults to emulated TLS and `--no-rosegment -z norelro`), the glibc VFS overlay (the native swift-frontend injects `glibc.modulemap` itself), the Xcode shortcuts; interface verification stays on. The configure also passes `-Wno-error=c++98-compat-extra-semi` for Haiku's `<sys/cdefs.h>`, as the cross build does.

**The fork hang.** In both runs, which predate the `fix/vfork-heap-safe` fix (section 4), the overlay's `-j 8 -num-threads 8` compile hit the swift-driver fork hang (section 5): the step waited, was killed by hand on the VM, and was rerun as `overlay manifest`, which then took 3 s. That was true of runs 1 and 2 only; runs 3 and 4 below were unattended.

**Runs 3 and 4, on the fixed OS.** Two further runs on RenkuOS-swift-test (4 vCPUs), each all steps at `-j8`, exit 0, no manual kill, with the native SDK tests and the Foundation combo passing. Their output is kept apart from runs 1 and 2.

| Run | OS build | Wall | stdlib_build | overlay | Output |
|---|---|---|---|---|---|
| 3 | vfork-fixed (7b6d692c8b) | 425 s | 313 s | 3 s | `build/selfhost/run3-vfork/` |
| 4 | full integration (f247851bc6) | 389 s | 285 s | 4 s | `build/selfhost/run4-integration/` |
| 5 | f247851bc6, C++ interop on (ece30cc), Mac heavily loaded (load average about 200) | 1505 s | 1190 s | 13 s | `build/selfhost/run5-cxx-interop/` |

## 8. Integration test VM (RenkuOS-swift-test)

- **OS build:** branch `test/swift-integration` at 520f220d5b is `stable/arm64` 5ab4dd4ff3 merged (`--no-ff`) with `arm64/loader-tlsdesc`, `arm64/user-tbi`, `fix/swift-posix-compat`, `perf/libroot-malloc-adaptive` and `perf/arm64-idle-poll`; `fix/vfork-heap-safe` has since been merged into it as 7b6d692c8b. Built with jam `@nightly-anyboot` in Docker, no downloads. ISO: `/Users/arsatori/Sources/local/RenkuOS/build-arm64/RenkuOS-arm64-swift-integration.iso`, haiku package `r1~beta6_hrev60072_1146_dirty` ("dirty" comes from the build volume's working tree; the contents match the branch).
- **VM:** new Parallels VM `RenkuOS-swift-test`, 4 vCPUs, 8 GB, 64 GB sparse disk made from the ISO with `build-vm/make-disk.sh`. Use it with `VM=RenkuOS-swift-test` on `ssh.sh` and `vm-up.sh`. The first boot needed one stop and start for sshd (a known quirk). `pkgman` points at the local repo only.
- **Package activation:** `pkgman install -y swift_lang_bin-6.4.3-1-arm64.hpkg` activated it; the only missing dependency was libexecinfo, installed from the local repo. `swift`, `swiftc` and `swift-frontend --version` print Swift 6.4.3 for aarch64-unknown-haiku. It survives reboots and writes nothing outside the package.
- **Tests against the installed package, all pass:** native-swift 14/14 (`SWIFTC=/boot/system/bin/swiftc`, no legacy-driver fallback), native-clang 6/6 (`CLANG=/boot/system/develop/tools/swift/bin/clang`), tls-probe 4/4 (native TLSDESC binaries now load, thanks to the loader branch), swift-hello, dispatch 15/15, concurrency 5/5, foundation, corelibs-foundation 6/6 with networking. The cross-built runners bundle their own SDK, so they test the OS build, not the package. The new runner options are committed in ac2461d.
- **Performance on Parallels** (ns/op, best of 5; the host was busy with another build, so treat as rough), `idle_poll` 0 to 50:

| Benchmark | idle_poll 0 | idle_poll 50 |
|---|---|---|
| sem_pingpong | 22089 | 3967 |
| kernel_sem_pingpong | 23542 | 2899 |
| ppoll_pipe_pingpong | 31035 | 7666 |
| thread_create_join | 53895 | 20636 |
| group_notify | 163361 | 30646 |
| async_roundtrip | 28018 | 10581 |
| sync_contended | 11024 | 2919 |
| group_wait | 30001 | 1858 |

  Same-CPU (`PIN=1` `sem_pingpong` about 3300) and uncontended paths (`async_serial` about 110, `malloc_xthread` about 75) are unchanged. So `idle_poll` 50 makes cross-CPU wake-ups 4 to 15 times faster. Idle cost: the idling VM used 8.0% of a host core at `idle_poll` 0 against 9.2 to 10.2% at 50. A separate noisy idle state at 57 to 59% host CPU showed up with both settings (section 5). There is no same-VM baseline without the OS changes.
- **lockbench on Parallels:** libroot's old mutex policy took 9323 ns per critical section with 92% of lock calls going to the kernel (`idle_poll` 0); spinning 10 to 200 us gives 44 to 150 ns with at most 0.15% kernel calls; the image's adaptive heap mutex (50 us) gives 73 to 82 ns. So 50 us is enough on Parallels, about 120 times faster than before at `idle_poll` 0.
- **malloc_stress**, 60 s, 4 runs: 0 bad blocks, 4.2 to 5.3 M cross-thread blocks and about 1780 forks per run with 0 bad, team RAM growth 1.0 to 1.7 MiB: PASS.
- **Not verified:** the package on a system without `haiku_devel` or gcc; booting the ISO from a CD (only the disk made from it).

### Full integration build (f247851bc6)

- **ISO:** `/Users/arsatori/Sources/local/RenkuOS/build-arm64/RenkuOS-arm64-swift-integration-all.iso`, sha256 `47917e82d463a18e177e466ba085042e6edb71d39a8eba951805bc493ad5d458`. Rollback: the earlier build is in `RenkuOS-arm64-swift-integration-vfork.iso`.
- **Deploy:** in place, by swapping the haiku and haiku_devel packages on the stopped disk with `bfs_shell`; `pkgman` cannot be used because the version string is unchanged. The VM now runs f247851bc6 at `idle_poll` 0 with swift_lang_bin active.
- **Marker:** `fork()` in the booted `libroot.so` calls `__env_before_fork`, which the previous build's does not. The EINTR change has no code marker; its test is the evidence.
- **Results, every check passed:**
  - the four libroot regression tests (sigdef, threads, eintr, fork_environ), 3 runs each, 12 of 12;
  - tls-probe 4/4, swift-hello 5/5, dispatch 15/15, concurrency 5/5, foundation 8/8, corelibs-foundation 6/6, native-clang 6/6 and native-swift 14/14, all against the installed package;
  - malloc_stress 60 s: 4.3 M blocks, 1838 forks, 0 bad;
  - self-host run 4 (section 7);
  - at `idle_poll` 50, `group_notify` 32295 ns/op and `sem_pingpong` 3804 ns/op, in line with the earlier runs; `idle_poll` was set back to 0 afterwards.
- **Not verified:** booting the ISO itself; rare intermittent failures, since each runner ran once; the regression tests on the old build in this round (their before and after results are the QEMU ones in section 4).

### Native-TLS SDK (db11b81)

- **What:** `HAIKU_TLS=native` builds the stdlib, libdispatch, swift-foundation and corelibs-foundation with native TLS (`-fno-emulated-tls`) and lld's default layout, into `build/<tree>-nativetls` and `build/haiku-arm64-nativetls-sdk`. The test runners take the same switch. The default build, the tarball and the hpkg are unchanged. The toolchain, package and self-host scripts refuse the switch.
- **Evidence:** the native libraries have no `__emutls` symbols. libswiftCore, `_Concurrency`, Observation and libdispatch have `R_AARCH64_TLSDESC` relocations and a PT_TLS segment; FoundationICU has TLSDESC relocations to libstdc++'s `__once_call`. Every library has four PT_LOADs and GNU_RELRO. To check: `build/host-llvm/bin/llvm-readelf -r -l` on `build/haiku-arm64-nativetls-sdk/usr/lib/swift/haiku/*.so`.
- **Results on RenkuOS-swift-test (f247851bc6), each suite once:** tls-probe 4/4, swift-hello 5/5, dispatch 15/15 (haiku_stress included), concurrency 5/5, foundation 8/8, corelibs-foundation 6/6.
- **Speed, best of 5:** a C TLS read in a library takes 13.4 ns instead of 21.9 to 23.6 ns (a plain call is 2.1 ns, `pthread_getspecific` 3.5 ns). A `@TaskLocal` read takes 15.0 ns instead of 24.0 ns. Task hops and Dispatch async show no measurable difference, because their cost is cross-CPU wake-ups.
- **Mixing:** a C or C++ TLS variable shared across a library boundary must be built the same way on both sides; otherwise the link fails, or `runtime_loader` refuses the image. Nothing is read wrongly in silence. Swift-only programs run with either SDK's libraries, because they share no TLS variable with the runtime.

**Test VM state (2026-11-25, evening):** RenkuOS-swift-test runs the integration build plus `fix/exec-from-any-thread`, from the packages in `scratchpad/integration-all/pkgs-d0f066ef84-exec-any-thread/`. The rollback is `pkgs-d0f066ef84-review/`. The swift_lang_bin with SwiftPM and the libdispatch fix (`e79aefb1…`) is installed.

### SwiftPM and XCTest (ed5635a, e9e378a, 4a598a9)

- **What:** following `notes/07-swiftpm-plan.md` phase A, the toolchain now has the Swift Package Manager: `swift-package` with `swift-build`, `swift-test`, `swift-run` and `swift-sdk`, built by `scripts/build-swiftpm-haiku.sh`, with Haiku patches for swift-system, swift-certificates, swift-crypto, swift-build, swiftpm and TSC. It also has swift-corelibs-xctest, built by `scripts/build-xctest-haiku.sh` with no patch. SwiftPM uses its native build system on Haiku, because Swift Build has no Haiku platform.
- **Results on RenkuOS-swift-test:** `tests/xctest` passes 5/5 against both SDKs. `tests/swiftpm` passes 8/8 against the build tree: init/build/run, `swift test` with XCTest passing and failing, a local path dependency, a C target, an incremental rebuild, a release build and a macro package, all offline. Against the installed package it passed 7/8 in the full run and the macro case 3/3 on rerun. native-swift (15/15) and native-clang (6/6) still pass.
- **Package:** tarball 228,710,316 bytes (sha256 `be93278a…3500`) and hpkg 368,302,762 bytes (sha256 `e79aefb1…685e`), both with the libdispatch fix below. The hpkg was built on RenkuOS-swift-test, so it requires haiku `_1146_dirty` or later. The earlier pairs are kept as `build/*.bak-pre-swiftpm` and `build/*.bak-pre-dispatch-tsd`. The recipe is RenkuOSPorts-swift 52e0a2768, with its checksum updated after.
- **Found along the way:** TSC and swiftpm decoded `wait()` status with Linux's layout, so failures looked like "signal 1" and git's exit 128 looked like success. That is fixed in the patches.
- **Fixed (2f7c2fb), an intermittent crash at thread exit:** once in about 8 macro builds, llbuild's thread crashed in `_libdispatch_tsd_cleanup`. Under emulated TLS, libdispatch's per-thread data lived in libgcc's emutls block. CoreFoundation's second `libdispatch_init()` put libdispatch's key after the emutls key, so emutls freed the data before libdispatch's cleanup read it. On Haiku the data is now a heap block owned by the dispatch key. With the installed package, the macro build passes 10/10 and every suite passes.
- **Open:**
  - The same class of risk remains for C++ `thread_local` destructors under emulated TLS: libroot has no `__cxa_thread_atexit_impl`. libroot_debug's guarded heap has no `get_allocation_info`, so `malloc_usable_size` crashes under `MALLOC_DEBUG=g`.
  - `exec()` is allowed only from a team's main thread (`exec_team()`), so `swift run` spawns instead of exec'ing. This is a RenkuOS kernel limitation, and POSIX allows exec from any thread.
  - swift-testing and the swiftbuild build system are not ported.

## 9. Next steps (not started)

1. You decide on merging, pushing and deploying (section 6).
2. C++ interop, as planned in `notes/06-cxx-interop-plan.md`. Steps 1, 2 and 4 are done (da46d19): both SDKs have the `Cxx` and `CxxStdlib` overlays, and `tests/cxx-interop` passes 8 of 8 against each on RenkuOS-swift-test. Step 3 is done too (86eafb1): a clean rebuild of the compiler and the driver against the SDK with the overlays needed no change, and on RenkuOS-swift-test the rebuilt toolchain compiles and runs an interop program itself, with no VFS overlay and `swiftCxxStdlib` autolinked (`native-swift` 15/15 with the new `cxx` case, `native-clang` 6/6). The toolchain trees from before the rebuild are kept as APFS clones in `build/*.bak-da46d19` (about 4.8 GB, since the rebuilt trees no longer share blocks with them) and can be deleted. Step 6 is done (8af8d8a, RenkuOSPorts-swift 299422091): the package ships the overlays and `<swift/bridging>`, and installed on RenkuOS-swift-test it passes `native-swift` 15/15 and `native-clang` 6/6. Step 5 is done (ece30cc): RenkuOS builds `Cxx` and `CxxStdlib` itself with no VFS overlay, and the 8 `tests/cxx-interop` cases and the `cxx` program, compiled on RenkuOS against those overlays, all pass (self-host run 5, section 7). The native overlays match the cross ones apart from the usual few bytes in the module files, and `libswiftCxxStdlib.a`, which is 660 bytes larger natively for a reason not yet found. Step 7 is done (0989c76): on RenkuOS-swift-test the installed package passes every `tests/webkit-probe` check, and WebKit's detection would turn its Swift features on (C++ interop supported, `COMPILER_IS_CLANG` with the toolchain's clang, base-class annotations at 6.4.3). A WebKit configure on RenkuOS needs the toolchain's `clang`/`clang++` as C/C++ compilers (the system gcc keeps Swift off), `CMAKE_Swift_COMPILER=/boot/system/bin/swiftc`, and the CPU-count workaround above. CMake 4.4.4 has no Haiku Swift platform or linker files (`Platform/Haiku-Apple-Swift.cmake`, `Platform/Linker/Haiku-Swift.cmake`), so `CMAKE_Swift_LINK_MODE` is empty and `ENABLE_EXPORTS` gets no `--export-dynamic`; the probe did not need them. CMake's Swift link step does not pass the target's compile options, such as `-cxx-interoperability-mode`, which step 8 may need to add as link options. Step 8 is done (8530a13): the `mixed` case builds a WebKit-style Swift/C++ project on RenkuOS in one `cmake --build`, its output matches, and a new exposed Swift function rewrites the header and recompiles the C++ that includes it; `mixed-native` passes too. No link options were needed: linking the static Swift library makes swiftc the linker, which autolinks the interop libraries. The Swift library must be static (as WebKit links it): internal `@_expose(Cxx)` functions are hidden, so a shared library does not export them. C++23 targets need `CMAKE_CXX_SCAN_FOR_MODULES OFF`, because the toolchain has no clang-scan-deps. Left: step 9 (research against WebKit's real headers, once a WebKit tree is on disk), and the open items above. Found while testing: `std::expected`'s `value()` and `error()` cannot be called from Swift (they return references), and `===` does not work on foreign reference types. A first Be API GUI program is done (`tests/gui-hello`, verified 2026-11-25): a "Hello, World!" window written in Swift through C++ interop, linked with `-lbe`; `VM=RenkuOS-swift-test tests/gui-hello/run.sh` cross-compiles it, runs it in the VM's desktop, takes a screenshot (`build/gui-hello/gui-hello.png`) and quits it with `hey`, and passed twice. RenkuOS's own `/boot/system/bin/swiftc` (6.4.3) also builds it on the VM in about a second with `swiftc -cxx-interoperability-mode=default -I . gui-hello.swift -lbe -o gui-hello-native`, no extra flags, and the binary opened the same window and quit cleanly. Swift cannot import `BApplication`, `BWindow` or `BView` directly because they are non-copyable, so the test has a shim header, `Hello.h`, with its own subclasses `HelloApp` and `HelloWindow` marked `SWIFT_IMMORTAL_REFERENCE` on their definitions. Swift imports those even though the Be bases cannot be imported, but inherited Be members are not callable from Swift, so each needed call is a wrapper method; a static `create()` imports as an Optional. Swift also cannot subclass C++ classes or override virtuals. Three ways around the shim were tried and failed: API notes (not applied to non-modular system headers); attributed forward declarations with `SWIFT_IMMORTAL_REFERENCE` before the includes (the `retain:` and `release:` `swift_attr` are not inherited by the definition, so the import stops with "must have 'retain:' Swift attribute"); and `#pragma clang attribute push(... apply_to=record)` around the includes, which also marks incomplete private types such as `BPrivate::BDirectMessageTarget` and crashes the ClangImporter (assertion `decl->hasDefinition()` in `CxxRecordDeclDescriptor`, `ClangImporterRequests.h:836`). Quirks of the runner: Haiku's `screenshot -s` exits 112 even on success, and Haiku's `ps` prints full command lines, so a `grep` for the program matches itself. Not verified: closing the window by hand (the `QuitRequested` path) and the `HAIKU_TLS=native` variant. Both the ClangImporter assertion on incomplete reference types and the `swift_attr` not being inherited from forward declarations are worth reporting upstream, and will matter for WebKit later. The native-TLS SDK is done (section 8). The shipped toolchain keeps emulated TLS until the loader branch is deployed everywhere it runs.
3. A native-build recipe, later.
