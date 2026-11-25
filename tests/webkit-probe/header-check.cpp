// Compiled with clang++ -std=c++2b -fsyntax-only against the header that -emit-clang-header-path
// generated, as WebKit's C++ includes WebKit-Swift-Generated.h.
#include "Probe-Swift.h"

int probe() { return static_cast<int>(Probe::probeLength(1) + Probe::probeInternalTwice(2)); }
