# On-device code signing (PSTouchCodeSign)

iOS only runs code that carries a valid signature. The PS1, PS2 and PS3 apps make
native code on the device, so they sign it there with the player's own Apple signing
certificate: the same one the app was installed with (by SideStore, AltStore or Xcode).

## What the player does

1. Gets their signing certificate as a `.p12` file, with its password.
2. In the app: picks the file and types the password, once.

The app keeps the private key and the certificates in its own keychain (this device
only, readable after the first unlock). The password opens the file once and is never
stored, logged or shown. Apple's WWDR intermediates and roots are built in, so a
`.p12` that holds only the certificate itself works.

## The screen (PSTouchCodeSignUI, iPhone and iPad)

`PSTouchSigningCertificate` is the shared "Signing certificate" screen: a file picker, a
password field, a status card in plain words, help on where to get the file, and a
Remove button. Add it as a settings row:

```swift
import PSTouchCodeSignUI
LauncherItem("signing-certificate", "Signing certificate",
             detail: PSTouchSigningCertificate.statusText,   // "Ready", "Not set up", ...
             icon: "checkmark.seal", group: "System") {
    PSTouchSigningCertificate.present(from: nil) { changed in /* redraw the row */ }
}
```

Objective-C: `[PSTouchSigningCertificate presentFrom:nil completion:^(BOOL changed) {...}]`.
Before making code, check `PSTouchSigningCertificate.canSign`; if it is false, open the screen
instead of failing later. CMake target `PSTouchCodeSignUI` (iOS only), SwiftPM product
`PSTouchCodeSignUI`.

## Calls (C, `#include "nfs_codesign.h"`)

| Call | What it does |
| --- | --- |
| `nfs_codesign_import_p12(p12, len, password, err, err_len)` | Opens the file, checks the key matches the certificate and that Apple issued it, saves both. 0 = OK. |
| `nfs_codesign_status(name, name_len, team, team_len)` | 1 if a certificate is saved, with its name and team ID. |
| `nfs_codesign_check_install()` | 2 = the certificate is in this app's provisioning profile (code will load); 1 = same team, other certificate; -1 = other team; -2 = no profile; 0 = none saved. |
| `nfs_codesign_sign_path(path, err, err_len)` | Signs the Mach-O file in place. 0 = OK. Fits `ps2_ondevice_set_signer(nfs_codesign_sign_path)`. |
| `nfs_codesign_forget()` | Deletes the saved certificate. |

Lower level: `nfs_signer_from_p12`, `nfs_signer_from_key` and `nfs_sign_macho` sign a
buffer with a signer you hold yourself.

## What the code must look like

- Thin arm64 Mach-O (dylib or bundle).
- Linked with `-Wl,-adhoc_codesign` (or signed ad hoc) so it has an `LC_CODE_SIGNATURE`
  load command at the end of `__LINKEDIT`. The signature there is replaced.
- Load it with `dlopen` after signing. Do not change the file after signing: iOS checks
  every page.

## Making the code (PSTouchCompile, C++)

`Sources/PSTouchCompile` holds the compiler and linker that make this code inside the
app, shared by the PS2 and PS3 apps. They need clang, lld and LLVM built for iOS, so
they are not a Swift package target: a CMake host adds the two `.cpp` files to its own
target, with `include/` and the LLVM headers on the include path, `-fno-rtti` (LLVM
is built without RTTI) and `ONDEVICE_HAVE_LLD=1`.

- `ondevice::compile_to_object(source, object, args, log)`: clang as a library, one
  file per call, safe on several threads at once.
- `ondevice::link_library(job, log)`: lld as a library, one link at a time. Makes a
  dylib, or a bundle when `job.bundle_loader` names the app's executable (code that
  calls into the app). `job.system_symbols` adds C library names the code calls
  itself; the device has no SDK, so libSystem is a stub of names written next to the
  output. Output is linked with `-adhoc_codesign`, ready for the signer below.

Tested on the Mac (iOS LLVM libraries run as Mac Catalyst): a dylib gets
`@rpath/<name>`, a bundle resolves symbols from its loader, a missing C library name is
refused until it is added. PS2 on the iPad: every library HP2 plays with was compiled
and linked by this code.

## What it writes

The same as `codesign --sign`: a SuperBlob with a SHA-256 CodeDirectory (version
0x20400, 4 KiB pages, team ID, exec segment), an empty requirement set, and a CMS
signature with Apple's CDHash attributes. RSA and P-256 keys. Uses only
Security.framework and CommonCrypto, no downloads.

## Tested

- Mac: `codesign --verify` passes ("valid on disk", "satisfies its Designated
  Requirement"); `openssl cms -verify` passes.
- Screen (iPhone simulator): wrong password shows "Wrong password for the certificate
  file."; a good file saves and shows the certificate's name; Remove asks first, then clears it.
- iPad (iPadOS 27.4): imports, saves, signs in about 1 ms. A non-Apple certificate,
  an ad-hoc signature, a broken signature and code changed after signing are all
  refused. With a same-team certificate signed on the Mac, `dlopen` works.
