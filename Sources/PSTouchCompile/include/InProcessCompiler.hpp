#pragma once
// Compiling inside the app. iOS apps may not start other programs, so clang runs here as a library, on the calling thread.
// This is the part of on-device translation that turns the C++ a recompiler wrote into machine code (PS2 and PS3 apps).
#include <string>
#include <vector>

namespace ondevice {

// Compiles one C or C++ file to an object file. `args` are the driver arguments as clang++ takes them (-O1, -std=gnu++20,
// -I..., -target, -isysroot, -resource-dir, ...), without the input, -c or -o. Diagnostics are appended to `log`.
// Safe to call from several threads at once (each call has its own compiler instance).
bool compile_to_object(const std::string &source, const std::string &object, const std::vector<std::string> &args,
                       std::string &log);

}  // namespace ondevice
