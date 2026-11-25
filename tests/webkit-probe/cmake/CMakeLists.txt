# WebKit's Swift detection, reconstructed for RenkuOS (tests/webkit-probe/run.sh, case cmake).
# Not WebKit code; each part names the WebKit function (Source/cmake, main) it mirrors. Fails the
# configure unless WebKit would turn its Swift features on by default for a GTK/WPE-style port.
# 3.29 sets CMP0157 NEW (the Swift compilation mode WebKit needs).
cmake_minimum_required(VERSION 3.29)
project(WebKitSwiftProbe LANGUAGES C CXX Swift)

cmake_policy(GET CMP0157 cmp0157)
message(STATUS "CMP0157: ${cmp0157}")
if (NOT cmp0157 STREQUAL "NEW")
    message(FATAL_ERROR "CMP0157 is not NEW")
endif ()
foreach (var CMAKE_SYSTEM_NAME CMAKE_SYSTEM_PROCESSOR CMAKE_CROSSCOMPILING CMAKE_C_COMPILER_ID
        CMAKE_CXX_COMPILER_ID CMAKE_CXX_COMPILER_VERSION CMAKE_Swift_COMPILER CMAKE_Swift_COMPILER_ID
        CMAKE_Swift_COMPILER_VERSION CMAKE_Swift_COMPILER_TARGET CMAKE_Swift_COMPILATION_MODE
        CMAKE_Swift_LINK_MODE CMAKE_Swift_FLAGS)
    message(STATUS "${var}: ${${var}}")
endforeach ()

# As WebKit's compiler flags set it (WebKitCompilerFlags.cmake, not read here: INFER).
if (CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    set(COMPILER_IS_CLANG ON)
endif ()
message(STATUS "COMPILER_IS_CLANG: ${COMPILER_IS_CLANG}")

# Mirrors WebKitFeatures.cmake _WEBKIT_DETECT_SWIFT_CXX_INTEROP_SUPPORT: typecheck an empty public
# function with -emit-clang-header-path and -emit-clang-header-min-access internal (Swift 6.3+).
# WebKit decides from stderr alone ("unknown argument: '-emit-clang-header-min-access'"); this
# reports that verdict and also requires exit status 0 and the header.
# @param result_var set to TRUE if both verdicts pass.
function(probe_swift_cxx_interop_support result_var)
    execute_process(COMMAND "${CMAKE_Swift_COMPILER}" --version OUTPUT_VARIABLE version ERROR_QUIET)
    string(REGEX REPLACE "\n.*" "" version "${version}")
    message(STATUS "swiftc --version: ${version}")
    set(src "${CMAKE_BINARY_DIR}/CMakeFiles/swift-interop-probe.swift")
    set(hdr "${CMAKE_BINARY_DIR}/CMakeFiles/swift-interop-probe.h")
    file(WRITE "${src}" "public func __probe() {}\n")
    execute_process(COMMAND "${CMAKE_Swift_COMPILER}" -typecheck -emit-clang-header-path "${hdr}"
            -Xfrontend -emit-clang-header-min-access -Xfrontend internal "${src}"
        RESULT_VARIABLE status OUTPUT_QUIET ERROR_VARIABLE stderr)
    set(webkit_verdict TRUE)
    if (stderr MATCHES "unknown argument: '-emit-clang-header-min-access'")
        set(webkit_verdict FALSE)
    endif ()
    set(strict_verdict FALSE)
    if (status EQUAL 0 AND EXISTS "${hdr}")
        set(strict_verdict TRUE)
    endif ()
    message(STATUS "interop probe: exit ${status}, WebKit verdict ${webkit_verdict}, strict ${strict_verdict}, stderr: ${stderr}")
    file(REMOVE "${src}" "${hdr}")
    if (webkit_verdict AND strict_verdict)
        set(${result_var} TRUE PARENT_SCOPE)
    else ()
        set(${result_var} FALSE PARENT_SCOPE)
    endif ()
    string(REGEX MATCH "Swift version ([0-9]+(\\.[0-9]+)*)" match "${version}")
    set(swift_version_number "${CMAKE_MATCH_1}" PARENT_SCOPE)
endfunction()

# Mirrors the Swift default in WebKitFeatures.cmake WEBKIT_OPTION_BEGIN.
set(swift_features_default OFF)
if (CMAKE_CROSSCOMPILING AND NOT CMAKE_Swift_COMPILER_TARGET)
    message(STATUS "cross-compiling without CMAKE_Swift_COMPILER_TARGET: Swift off")
elseif (COMPILER_IS_CLANG)
    probe_swift_cxx_interop_support(interop_ok)
    set(swift_features_default ${interop_ok})
endif ()
message(STATUS "Swift C++ interop supported: ${swift_features_default}")
message(STATUS "ENABLE_BACK_FORWARD_LIST_SWIFT and ENABLE_IPC_TESTING_SWIFT default: ${swift_features_default}")
if (swift_version_number VERSION_GREATER_EQUAL 6.4)
    message(STATUS "ENABLE_SWIFT_BASE_CLASS_ANNOTATIONS default: ON (Swift ${swift_version_number})")
else ()
    message(STATUS "ENABLE_SWIFT_BASE_CLASS_ANNOTATIONS default: OFF (Swift '${swift_version_number}')")
endif ()
if (NOT swift_features_default)
    message(FATAL_ERROR "WebKit would leave Swift off")
endif ()

# Mirrors WebKitMacros.cmake WEBKIT_QUERY_SWIFT_TARGET_INFO and the reads of
# WEBKIT_SETUP_SWIFT_AND_GENERATE_SWIFT_CPP_INTEROP_HEADER.
set(target_info_args)
if (CMAKE_Swift_COMPILER_TARGET)
    list(APPEND target_info_args -target ${CMAKE_Swift_COMPILER_TARGET})
endif ()
separate_arguments(swift_flags NATIVE_COMMAND "${CMAKE_Swift_FLAGS}")
execute_process(COMMAND "${CMAKE_Swift_COMPILER}" -print-target-info ${target_info_args} ${swift_flags}
    OUTPUT_VARIABLE target_info COMMAND_ERROR_IS_FATAL ANY)
string(JSON runtime_resource_path GET "${target_info}" paths runtimeResourcePath)
string(JSON runtime_library_path GET "${target_info}" paths runtimeLibraryPaths 0)
message(STATUS "runtimeResourcePath: ${runtime_resource_path}")
message(STATUS "runtimeLibraryPaths[0]: ${runtime_library_path}")

# WEBKIT_SWIFT_CXX_INTEROP_FLAGS (WebKitSwiftFlags.cmake) and its language mode.
add_executable(webkit-swift-probe main.swift)
target_compile_options(webkit-swift-probe PRIVATE
    "SHELL:-swift-version 6" -cxx-interoperability-mode=default "SHELL:-Xcc -std=c++2b")
