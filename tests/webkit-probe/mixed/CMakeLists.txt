# Swift and C++ mixed the way WebKit mixes them, built with the toolchain installed on RenkuOS
# (notes/06-cxx-interop-plan.md, step 8; tests/webkit-probe/run.sh, case mixed). Not WebKit code;
# each part names the WebKit function or file (Source/cmake, main) it mirrors.
#   MixedCxx    C++ shared library: header-only types (include/Mixed.h) and Mixed.cpp
#   MixedSwift  Swift static library that calls MixedCxx through a module map, and the C++ header
#               generated from its @_expose(Cxx) functions (MixedSwift-Swift.h)
#   mixed       C++ executable that includes that header and calls MixedSwift
# No link options are needed: linking the static Swift library makes Swift the executable's linker
# language, so swiftc links it, autolinks the Swift and interop libraries (swiftCxx,
# swiftCxxStdlib, stdc++) from the Swift objects, and CMake adds the C++ implicit libraries.
# MIXED_NATIVE_TLS=ON builds the C and C++ code with native TLS instead of the toolchain's default
# emulated TLS (needs a TLSDESC-capable runtime_loader).
# 3.29 sets CMP0157 NEW (the Swift compilation mode WebKit needs).
cmake_minimum_required(VERSION 3.29)
project(Mixed LANGUAGES C CXX Swift)

option(MIXED_NATIVE_TLS "Build C and C++ with native TLS" OFF)
# No C++20 modules here, and the toolchain has no clang-scan-deps, which C++23 targets would run.
set(CMAKE_CXX_SCAN_FOR_MODULES OFF)

# As WebKitMacros.cmake WEBKIT_SETUP_SWIFT_AND_GENERATE_SWIFT_CPP_INTEROP_HEADER reads them: the
# resource directory has swiftToCxx/ for the generated header. The toolchain's include/ (with
# <swift/bridging>) and lib/haiku-emutls-once.o sit next to it in the swift_lang_bin package.
execute_process(COMMAND "${CMAKE_Swift_COMPILER}" -print-target-info
    OUTPUT_VARIABLE target_info COMMAND_ERROR_IS_FATAL ANY)
string(JSON swift_resource_dir GET "${target_info}" paths runtimeResourcePath)
cmake_path(GET swift_resource_dir PARENT_PATH swift_lib_dir)
cmake_path(GET swift_lib_dir PARENT_PATH swift_toolchain_dir)

# Our own module map reaches the Swift compiler through a VFS overlay that places it in include/,
# as WebKit's Source/cmake/linux-modulemaps/vfs-overlay.yaml.in places its glib and libsoup maps.
set(vfs_overlay "${CMAKE_CURRENT_BINARY_DIR}/vfs-overlay.yaml")
file(CONFIGURE OUTPUT "${vfs_overlay}" @ONLY CONTENT [[
{
  "version": 0,
  "case-sensitive": "false",
  "roots": [
    {
      "name": "@CMAKE_CURRENT_SOURCE_DIR@/include",
      "type": "directory",
      "contents": [
        { "name": "module.modulemap", "type": "file", "external-contents": "@CMAKE_CURRENT_SOURCE_DIR@/mixed.modulemap" }
      ]
    }
  ]
}
]])

# WEBKIT_SWIFT_CXX_INTEROP_FLAGS (WebKitSwiftFlags.cmake), the language mode, the overlay, and a
# module cache in the build directory. One string for both the library and the header command.
set(swift_flags "-swift-version 6 -cxx-interoperability-mode=default -Xcc -std=c++2b \
-I ${CMAKE_CURRENT_SOURCE_DIR}/include -Xcc -ivfsoverlay -Xcc ${vfs_overlay} \
-module-cache-path ${CMAKE_BINARY_DIR}/ModuleCache")
if (MIXED_NATIVE_TLS)
    add_compile_options($<$<COMPILE_LANGUAGE:C,CXX>:-fno-emulated-tls>)
    string(APPEND swift_flags " -Xcc -fno-emulated-tls")
endif ()

## Links the toolchain's haiku-emutls-once.o into target, which calls std::call_once.
# shortcut: libstdc++'s std::call_once does not link under the toolchain's default emulated TLS
# without this object (scripts/haiku-emutls-once.cpp); drop it, and this function, once the
# toolchain builds with native TLS (MIXED_NATIVE_TLS=ON already does without it).
# @param target an executable or shared library target.
function(mixed_link_call_once target)
    if (NOT MIXED_NATIVE_TLS)
        target_link_libraries(${target} PRIVATE "${swift_lib_dir}/haiku-emutls-once.o")
    endif ()
endfunction()
if (NOT MIXED_NATIVE_TLS AND NOT EXISTS "${swift_lib_dir}/haiku-emutls-once.o")
    message(FATAL_ERROR "no ${swift_lib_dir}/haiku-emutls-once.o")
endif ()

add_library(MixedCxx SHARED Mixed.cpp)
target_compile_features(MixedCxx PUBLIC cxx_std_23)
target_include_directories(MixedCxx PUBLIC include "${swift_toolchain_dir}/include")
mixed_link_call_once(MixedCxx)

# Static, as WebKit builds its Swift into the same image as the C++ that calls it: an internal
# @_expose(Cxx) function has hidden visibility, so a shared library would not export it.
set(swift_sources Values.swift Exposed.swift)
add_library(MixedSwift STATIC ${swift_sources})
target_compile_options(MixedSwift PRIVATE "SHELL:${swift_flags}")
target_link_libraries(MixedSwift PUBLIC MixedCxx)

# Mirrors WEBKIT_SETUP_SWIFT_AND_GENERATE_SWIFT_CPP_INTEROP_HEADER: a custom command typechecks
# the Swift sources with the target's flags and writes the header; a custom target owns it, and
# add_dependencies makes every C++ target that includes it wait for it. Ninja's depfiles then
# rebuild that C++ whenever the header changes (swiftc does not rewrite an unchanged header).
set(swift_header "${CMAKE_CURRENT_BINARY_DIR}/MixedSwift-Swift.h")
separate_arguments(swift_flag_list UNIX_COMMAND "${swift_flags}")
list(TRANSFORM swift_sources PREPEND "${CMAKE_CURRENT_SOURCE_DIR}/" OUTPUT_VARIABLE swift_paths)
add_custom_command(OUTPUT "${swift_header}"
    COMMAND "${CMAKE_Swift_COMPILER}" -typecheck -module-name MixedSwift ${swift_flag_list}
        -emit-clang-header-path "${swift_header}"
        -Xfrontend -emit-clang-header-min-access -Xfrontend internal
        -Xfrontend -clang-header-expose-decls=has-expose-attr-or-stdlib ${swift_paths}
    DEPENDS ${swift_paths} include/Mixed.h mixed.modulemap "${vfs_overlay}"
    COMMENT "Generating MixedSwift-Swift.h" VERBATIM)
add_custom_target(MixedSwiftHeader DEPENDS "${swift_header}")

add_executable(mixed main.cpp)
target_include_directories(mixed PRIVATE "${CMAKE_CURRENT_BINARY_DIR}" "${swift_resource_dir}")
target_link_libraries(mixed PRIVATE MixedSwift)
add_dependencies(mixed MixedSwiftHeader)
mixed_link_call_once(mixed)
