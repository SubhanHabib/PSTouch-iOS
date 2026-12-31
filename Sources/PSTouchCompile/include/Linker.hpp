#pragma once
// Linking object files made on the device into a library the app can load (iOS apps may not start ld): lld's Mach-O driver
// runs here as a library. The result is signed afterwards by PSTouchCodeSign, which replaces the ad hoc signature lld leaves.
#include <string>
#include <vector>

namespace ondevice {

struct LinkJob {
    std::vector<std::string> objects;
    std::string output;
    std::string target = "arm64-apple-ios17.0";  // gives -platform_version: ios or ios-simulator, and the minimum version
    // Empty: a dylib, install name @rpath/<file name>. Set: a bundle (-bundle -bundle_loader <this path>) whose undefined
    // symbols this executable provides, for code that calls into the app directly (PS3's translated code).
    std::string bundle_loader;
    // C library functions the code calls itself (with the leading underscore, e.g. "_printf"). They are added to the ones a
    // compiler may call on its own, which are always there. The device has no SDK: libSystem is a stub of these names only.
    std::vector<std::string> system_symbols;
};

// False when lld is not built in (ONDEVICE_HAVE_LLD) or the link failed; lld's messages are appended to `log`.
// One link runs at a time (lld keeps global state); the stub libSystem.tbd is written next to `output`.
bool link_library(const LinkJob &job, std::string &log);

}  // namespace ondevice
