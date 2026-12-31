// Linking code made on the device into a dylib or a bundle, with lld's Mach-O driver as a library (an app may not start ld).
// PS2's translated code calls its runtime only through a table handed over at load, so it is a plain dylib; PS3's calls into
// the app, so it is a bundle with the app as its loader. Either way what is left undefined are C library functions: the few a
// compiler calls by itself (Most Wanted's whole PS2 boot ELF: ___stack_chk_fail, ___stack_chk_guard, _memset_pattern16) plus
// any the caller names. The device has no SDK, so the linker gets a stub of libSystem written here: names only.
#include "Linker.hpp"

#ifdef ONDEVICE_HAVE_LLD
#include "lld/Common/Driver.h"
#include "llvm/Support/raw_ostream.h"

#include <algorithm>
#include <fstream>
#include <iterator>
#include <mutex>

LLD_HAS_DRIVER(macho)

namespace ondevice {

namespace {

// "arm64-apple-ios17.0" -> {"ios", "17.0"}; "arm64-apple-ios17.0-simulator" -> {"ios-simulator", "17.0"}
void platform_of(const std::string &target, std::string &platform, std::string &version) {
    platform = "ios";
    version = "17.0";
    const std::size_t at = target.find("-ios");
    if (at == std::string::npos) return;
    std::string rest = target.substr(at + 4);
    const std::size_t dash = rest.find('-');
    if (dash != std::string::npos) {
        if (rest.substr(dash + 1) == "simulator") platform = "ios-simulator";
        rest = rest.substr(0, dash);
    }
    if (!rest.empty()) version = rest;
}

// The C library functions a compiler may call by itself on Darwin (llvm/lib/Analysis/TargetLibraryInfo.cpp, RuntimeLibcalls).
const char *const kCompilerSymbols[] = {
    "___stack_chk_fail", "___stack_chk_guard", "_memcpy", "_memmove", "_memset", "_memcmp", "_bcmp", "_bzero", "___bzero",
    "_memset_pattern4", "_memset_pattern8", "_memset_pattern16", "_abort",
    "_sqrt", "_sqrtf", "_floor", "_floorf", "_ceil", "_ceilf", "_trunc", "_truncf", "_round", "_roundf", "_rint", "_rintf",
    "_nearbyint", "_nearbyintf", "_fmod", "_fmodf", "_fmin", "_fminf", "_fmax", "_fmaxf", "_ldexp", "_ldexpf", "_frexp", "_frexpf",
    "_exp", "_expf", "_exp2", "_exp2f", "_log", "_logf", "_log2", "_log2f", "_log10", "_log10f", "_pow", "_powf",
    "_sin", "_sinf", "_cos", "_cosf", "_tan", "_tanf", "_atan", "_atanf", "_atan2", "_atan2f", "___sincos_stret", "___sincosf_stret",
    "___exp10", "___exp10f", "_lround", "_lroundf", "_llround", "_llroundf",
    "___divti3", "___udivti3", "___modti3", "___umodti3",
};

std::string system_stub(const std::vector<std::string> &extra) {
    std::vector<std::string> names(std::begin(kCompilerSymbols), std::end(kCompilerSymbols));
    for (const std::string &name : extra)
        if (std::find(names.begin(), names.end(), name) == names.end()) names.push_back(name);
    std::string list;
    for (const std::string &name : names) list += (list.empty() ? "" : ", ") + name;
    return "--- !tapi-tbd\n"
           "tbd-version: 4\n"
           "targets: [ arm64-ios, arm64-ios-simulator ]\n"
           "install-name: '/usr/lib/libSystem.B.dylib'\n"
           "current-version: 1351\n"
           "exports:\n"
           "  - targets: [ arm64-ios, arm64-ios-simulator ]\n"
           "    symbols: [ " + list + " ]\n"
           "...\n";
}

}  // namespace

bool link_library(const LinkJob &job, std::string &log) {
    // lld keeps global state while it links: one link at a time.
    static std::mutex one_at_a_time;
    std::lock_guard lock(one_at_a_time);

    std::string platform, version;
    platform_of(job.target, platform, version);
    const std::size_t slash = job.output.find_last_of('/');
    const std::string name = slash == std::string::npos ? job.output : job.output.substr(slash + 1);
    const std::string folder = slash == std::string::npos ? std::string(".") : job.output.substr(0, slash);
    const std::string stub = folder + "/libSystem.tbd";
    {
        std::ofstream file(stub, std::ios::binary | std::ios::trunc);
        file << system_stub(job.system_symbols);
        if (!file) {
            log += "cannot write " + stub + "\n";
            return false;
        }
    }
    std::vector<std::string> words = {"ld64.lld"};
    if (job.bundle_loader.empty())
        words.insert(words.end(), {"-dylib", "-install_name", "@rpath/" + name});
    else
        words.insert(words.end(), {"-bundle", "-bundle_loader", job.bundle_loader});
    words.insert(words.end(), {"-arch", "arm64", "-platform_version", platform, version, version, "-o", job.output, stub,
                               // lld signs ad hoc by default only for macOS. The signature leaves room for LC_CODE_SIGNATURE
                               // at the end of __LINKEDIT, which the app's signer (PSTouchCodeSign) replaces with the player's.
                               "-adhoc_codesign"});
    words.insert(words.end(), job.objects.begin(), job.objects.end());
    std::vector<const char *> argv;
    for (const std::string &w : words) argv.push_back(w.c_str());

    std::string out_text, err_text;
    llvm::raw_string_ostream out(out_text), err(err_text);
    const lld::Result result = lld::lldMain(argv, out, err, {{lld::Darwin, &lld::macho::link}});
    out.flush();
    err.flush();
    log += out_text;
    log += err_text;
    if (!result.canRunAgain) log += "lld cannot run again in this process: restart the app before the next build\n";
    return result.retCode == 0;
}

}  // namespace ondevice

#else

namespace ondevice {
bool link_library(const LinkJob &, std::string &log) {
    log += "this build has no linker (ONDEVICE_HAVE_LLD)\n";
    return false;
}
}  // namespace ondevice

#endif
