/* On-device code signing for generated arm64 Mach-O files (iOS and macOS).
 *
 * Signs a thin arm64 Mach-O (dylib or bundle) with the player's own signing
 * identity, imported from a PKCS#12 (.p12) file, so iOS will load it with
 * dlopen: the result is what `codesign --sign <identity>` makes, a SHA-256
 * CodeDirectory, an empty requirement set and a CMS signature with Apple's
 * CDHash attributes. Uses only Security.framework and CommonCrypto.
 *
 * The input must already have an LC_CODE_SIGNATURE load command at the end of
 * __LINKEDIT (link it with -Wl,-adhoc_codesign); its signature is replaced.
 *
 * Nothing here stores or logs the password; the private key is kept only in
 * the app's own keychain (see nfs_codesign_import_p12). */
#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct nfs_signer nfs_signer;

/* Imports the identity from a .p12 (kept in memory only, never the keychain).
 * extra_der: DER certificates to add to the chain, such as Apple's WWDR
 * intermediate and root, when the .p12 holds only the leaf. NULL on failure,
 * with a reason in err. */
nfs_signer* nfs_signer_from_p12(const void* p12, size_t p12_len, CFStringRef password,
                                const void* const* extra_der, const size_t* extra_len, int n_extra,
                                char* err, size_t err_len);
/* A signer from a private key and DER certificates: der[0] is the leaf, the
 * rest are candidates for the chain (any order). */
nfs_signer* nfs_signer_from_key(SecKeyRef key, const void* const* der, const size_t* len, int n,
                                char* err, size_t err_len);
SecKeyRef nfs_signer_key(const nfs_signer* s);
/* The chain the signature carries, leaf first. */
int nfs_signer_chain_count(const nfs_signer* s);
const void* nfs_signer_chain_der(const nfs_signer* s, int i, size_t* len);
/* Team ID (the certificate's OU), "" if none. */
const char* nfs_signer_team(const nfs_signer* s);
/* The certificate's common name. */
const char* nfs_signer_name(const nfs_signer* s);
void nfs_signer_free(nfs_signer* s);

/* Signs the Mach-O in *data (length *len) in place, growing or shrinking it.
 * *data must come from malloc; it may be reallocated. identifier is the code
 * signing identifier, e.g. "org.nfsrecomp.gen.probe". 0 on success. */
int nfs_sign_macho(const nfs_signer* s, const char* identifier, uint8_t** data, size_t* len,
                   char* err, size_t err_len);

/* The CDHash (first 20 bytes of the CodeDirectory's SHA-256) of the last
 * successful nfs_sign_macho on this thread, as 40 hex digits. */
const char* nfs_sign_last_cdhash(void);

/* ---- The app's saved signing certificate (same in the PS1, PS2 and PS3 apps) ----
 *
 * The player imports their .p12 once. The private key and the certificates go
 * into this app's own keychain (this device only, readable after the first
 * unlock); the password is used once to open the file and is never stored.
 * Apple's WWDR intermediates and roots are built in, so a .p12 that holds only
 * the leaf works. All functions are thread-safe. */

/* Opens the .p12, checks it, and saves it in place of any saved one. Returns 0,
 * or -1 with a reason for the player in err. */
int nfs_codesign_import_p12(const void* p12, size_t p12_len, const char* password, char* err, size_t err_len);
/* 1 if a certificate is saved. name/team (may be NULL) get its name and team ID. */
int nfs_codesign_status(char* name, size_t name_len, char* team, size_t team_len);
/* How the saved certificate fits this install, from embedded.mobileprovision:
 *   2 = the certificate is in this app's provisioning profile (code will load),
 *   1 = same team, but not this certificate (may not load),
 *   0 = no saved certificate, -1 = a different team (will not load),
 *  -2 = no provisioning profile in the app (App Store, TestFlight or unsigned). */
int nfs_codesign_check_install(void);
/* Deletes the saved certificate. */
void nfs_codesign_forget(void);

/* Signs the Mach-O file at path in place with the saved certificate (written to
 * a temporary file, then renamed over it). The identifier is
 * "org.nfsrecomp.gen." + the file name without its extension. 0 on success.
 * This matches the PS2 slot: ps2_ondevice_set_signer(nfs_codesign_sign_path). */
int nfs_codesign_sign_path(const char* path, char* err, unsigned long err_len);

#ifdef __cplusplus
}
#endif
