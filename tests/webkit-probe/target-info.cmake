# cmake -DJSON=<file> -P target-info.cmake: reads the output of swiftc -print-target-info with
# string(JSON), as WebKitMacros.cmake's WEBKIT_SETUP_SWIFT_AND_GENERATE_SWIFT_CPP_INTEROP_HEADER does,
# and fails unless the target is aarch64-unknown-haiku, paths.runtimeResourcePath is a directory
# with swiftToCxx/ (WebKit adds it to the C++ include path for the generated header) and every
# paths.runtimeLibraryPaths entry (WebKit links with entry 0) is a directory.
file(READ "${JSON}" info)
string(JSON triple GET "${info}" target triple)
string(JSON resource GET "${info}" paths runtimeResourcePath)
string(JSON nlibs LENGTH "${info}" paths runtimeLibraryPaths)
message("target.triple: ${triple}")
message("paths.runtimeResourcePath: ${resource}")
if(NOT triple STREQUAL "aarch64-unknown-haiku")
	message(FATAL_ERROR "target.triple is not aarch64-unknown-haiku")
endif()
if(NOT IS_DIRECTORY "${resource}" OR NOT EXISTS "${resource}/swiftToCxx/_SwiftCxxInteroperability.h")
	message(FATAL_ERROR "runtimeResourcePath is not a directory with swiftToCxx/")
endif()
if(nlibs EQUAL 0)
	message(FATAL_ERROR "paths.runtimeLibraryPaths is empty")
endif()
math(EXPR last "${nlibs} - 1")
foreach(i RANGE ${last})
	string(JSON lib GET "${info}" paths runtimeLibraryPaths ${i})
	message("paths.runtimeLibraryPaths[${i}]: ${lib}")
	if(NOT IS_DIRECTORY "${lib}")
		message(FATAL_ERROR "runtimeLibraryPaths[${i}] is not a directory")
	endif()
endforeach()
