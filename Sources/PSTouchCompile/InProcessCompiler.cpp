#include "InProcessCompiler.hpp"

#include <clang/Basic/DiagnosticOptions.h>
#include <clang/CodeGen/CodeGenAction.h>
#include <clang/Driver/CreateInvocationFromArgs.h>
#include <clang/Frontend/CompilerInstance.h>
#include <clang/Frontend/CompilerInvocation.h>
#include <clang/Frontend/TextDiagnosticPrinter.h>
#include <llvm/Support/TargetSelect.h>
#include <llvm/Support/VirtualFileSystem.h>
#include <llvm/Support/raw_ostream.h>

#include <memory>
#include <mutex>

namespace ondevice {

namespace {

// Only the ARM64 back end is linked into the app.
void init_targets() {
    static std::once_flag once;
    std::call_once(once, [] {
        LLVMInitializeAArch64TargetInfo();
        LLVMInitializeAArch64Target();
        LLVMInitializeAArch64TargetMC();
        LLVMInitializeAArch64AsmPrinter();
        LLVMInitializeAArch64AsmParser();
    });
}

}  // namespace

bool compile_to_object(const std::string &source, const std::string &object, const std::vector<std::string> &args,
                       std::string &log) {
    init_targets();
    // The driver turns clang++ arguments into the compiler's own; argv[0] only names it (pass -resource-dir for the headers).
    std::vector<std::string> words;
    words.reserve(args.size() + 5);
    words.push_back("clang++");
    words.insert(words.end(), args.begin(), args.end());
    words.insert(words.end(), {"-c", source});
    std::vector<const char *> argv;
    for (const std::string &w : words) argv.push_back(w.c_str());

    std::string text;
    llvm::raw_string_ostream out(text);
    llvm::IntrusiveRefCntPtr<llvm::vfs::FileSystem> files = llvm::vfs::getRealFileSystem();
    clang::DiagnosticOptions driver_options;
    auto driver_diags = clang::CompilerInstance::createDiagnostics(
        *files, driver_options, new clang::TextDiagnosticPrinter(out, driver_options), true);
    clang::CreateInvocationOptions how;
    how.Diags = driver_diags;
    how.VFS = files;
    std::shared_ptr<clang::CompilerInvocation> invocation = clang::createInvocation(argv, how);
    bool ok = false;
    if (invocation) {
        // createInvocation is made for tools and asks for a syntax check only: ask for the object file again.
        clang::FrontendOptions &frontend = invocation->getFrontendOpts();
        frontend.ProgramAction = clang::frontend::EmitObj;
        frontend.OutputFile = object;
        // The driver adds -disable-free (a compiler program exits right after, so it skips freeing): in the app that leaks
        // every file's syntax tree and module, gigabytes over a disc.
        frontend.DisableFree = false;
        invocation->getCodeGenOpts().DisableFree = false;
        clang::CompilerInstance compiler(invocation);
        compiler.createVirtualFileSystem(files);
        compiler.createDiagnostics(new clang::TextDiagnosticPrinter(out, compiler.getDiagnosticOpts()), true);
        clang::EmitObjAction action;
        ok = compiler.ExecuteAction(action);
    }
    out.flush();
    log += text;
    return ok;
}

}  // namespace ondevice
