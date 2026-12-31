/* The app's saved signing certificate and file signing. See nfs_codesign.h.
 *
 * Keychain items (this app's own keychain, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly):
 *   private key:  kSecClassKey, application tag "org.nfsrecomp.codesign.key"
 *   certificates: kSecClassGenericPassword, service "org.nfsrecomp.codesign", account "chain",
 *                 data = u32 count, then for each certificate u32 length + DER (little-endian).
 * The .p12 password is only used to open the file. */
#include "nfs_codesign.h"
#include "nfs_codesign_apple_ca.h"

#include <errno.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define KEY_TAG "org.nfsrecomp.codesign.key"
#define SERVICE "org.nfsrecomp.codesign"
#define MAXC 24

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static nfs_signer* g_signer;   /* loaded from the keychain on first use */
static int g_loaded;

static int say(char* err, size_t n, const char* fmt, ...)
{
    if (err && n) {
        va_list ap;
        va_start(ap, fmt);
        vsnprintf(err, n, fmt, ap);
        va_end(ap);
    }
    return -1;
}

static CFMutableDictionaryRef query(CFTypeRef cls)
{
    CFMutableDictionaryRef q = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks,
                                                         &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(q, kSecClass, cls);
    if (__builtin_available(macOS 10.15, iOS 13.0, *))
        CFDictionarySetValue(q, kSecUseDataProtectionKeychain, kCFBooleanTrue);
    if (cls == kSecClassKey) {
        CFDataRef tag = CFDataCreate(NULL, (const UInt8*)KEY_TAG, (CFIndex)strlen(KEY_TAG));
        CFDictionarySetValue(q, kSecAttrApplicationTag, tag);
        CFDictionarySetValue(q, kSecAttrKeyClass, kSecAttrKeyClassPrivate);
        CFRelease(tag);
    } else {
        CFDictionarySetValue(q, kSecAttrService, CFSTR(SERVICE));
        CFDictionarySetValue(q, kSecAttrAccount, CFSTR("chain"));
    }
    return q;
}

static void delete_items(void)
{
    CFMutableDictionaryRef q = query(kSecClassKey);
    SecItemDelete(q);
    CFRelease(q);
    q = query(kSecClassGenericPassword);
    SecItemDelete(q);
    CFRelease(q);
}

static void put_le32(CFMutableDataRef d, uint32_t v)
{
    const uint8_t b[4] = { (uint8_t)v, (uint8_t)(v >> 8), (uint8_t)(v >> 16), (uint8_t)(v >> 24) };
    CFDataAppendBytes(d, b, 4);
}

static uint32_t get_le32(const uint8_t* p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }

/* The key must match the certificate: sign a test digest, verify with the certificate's public key. */
static int key_matches(const nfs_signer* s)
{
    size_t len = 0;
    const void* leaf = nfs_signer_chain_der(s, 0, &len);
    CFDataRef d = CFDataCreate(NULL, (const UInt8*)leaf, (CFIndex)len);
    SecCertificateRef cert = d ? SecCertificateCreateWithData(NULL, d) : NULL;
    SecKeyRef pub = cert ? SecCertificateCopyKey(cert) : NULL;
    SecKeyRef key = nfs_signer_key(s);
    CFDictionaryRef attrs = SecKeyCopyAttributes(key);
    const int ec = attrs && CFEqual(CFDictionaryGetValue(attrs, kSecAttrKeyType), kSecAttrKeyTypeECSECPrimeRandom);
    if (attrs) CFRelease(attrs);
    const SecKeyAlgorithm alg = ec ? kSecKeyAlgorithmECDSASignatureMessageX962SHA256
                                   : kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256;
    CFDataRef msg = CFDataCreate(NULL, (const UInt8*)"nfs-codesign-check", 18);
    CFDataRef sig = pub ? SecKeyCreateSignature(key, alg, msg, NULL) : NULL;
    const int ok = sig && SecKeyVerifySignature(pub, alg, msg, sig, NULL);
    if (sig) CFRelease(sig);
    CFRelease(msg);
    if (pub) CFRelease(pub);
    if (cert) CFRelease(cert);
    if (d) CFRelease(d);
    return ok;
}

static int save(const nfs_signer* s, char* err, size_t en)
{
    delete_items();
    /* The private key: as a reference first, as raw key data if that is refused. */
    CFMutableDictionaryRef q = query(kSecClassKey);
    CFDictionarySetValue(q, kSecAttrAccessible, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly);
    CFDictionarySetValue(q, kSecValueRef, nfs_signer_key(s));
    OSStatus st = SecItemAdd(q, NULL);
    if (st != errSecSuccess) {
        CFDictionaryRemoveValue(q, kSecValueRef);
        CFDataRef raw = SecKeyCopyExternalRepresentation(nfs_signer_key(s), NULL);
        CFDictionaryRef attrs = SecKeyCopyAttributes(nfs_signer_key(s));
        if (raw && attrs) {
            CFDictionarySetValue(q, kSecAttrKeyType, CFDictionaryGetValue(attrs, kSecAttrKeyType));
            CFDictionarySetValue(q, kSecValueData, raw);
            st = SecItemAdd(q, NULL);
        }
        if (raw) CFRelease(raw);
        if (attrs) CFRelease(attrs);
    }
    CFRelease(q);
    if (st != errSecSuccess) return say(err, en, "Could not save the key in the keychain (error %d).", (int)st);

    CFMutableDataRef blob = CFDataCreateMutable(NULL, 0);
    const int n = nfs_signer_chain_count(s);
    put_le32(blob, (uint32_t)n);
    for (int i = 0; i < n; i++) {
        size_t len = 0;
        const void* der = nfs_signer_chain_der(s, i, &len);
        put_le32(blob, (uint32_t)len);
        CFDataAppendBytes(blob, (const UInt8*)der, (CFIndex)len);
    }
    q = query(kSecClassGenericPassword);
    CFDictionarySetValue(q, kSecAttrAccessible, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly);
    CFDictionarySetValue(q, kSecValueData, blob);
    st = SecItemAdd(q, NULL);
    CFRelease(q);
    CFRelease(blob);
    if (st != errSecSuccess) {
        delete_items();
        return say(err, en, "Could not save the certificate in the keychain (error %d).", (int)st);
    }
    return 0;
}

/* Called with g_lock held. */
static nfs_signer* load(char* err, size_t en)
{
    if (g_loaded) {
        if (!g_signer) say(err, en, "No signing certificate. Import your .p12 file first.");
        return g_signer;
    }
    CFMutableDictionaryRef q = query(kSecClassKey);
    CFDictionarySetValue(q, kSecReturnRef, kCFBooleanTrue);
    CFTypeRef key = NULL;
    OSStatus st = SecItemCopyMatching(q, &key);
    CFRelease(q);
    q = query(kSecClassGenericPassword);
    CFDictionarySetValue(q, kSecReturnData, kCFBooleanTrue);
    CFTypeRef chain = NULL;
    const OSStatus st2 = SecItemCopyMatching(q, &chain);
    CFRelease(q);
    nfs_signer* s = NULL;
    if (st == errSecSuccess && st2 == errSecSuccess && key && chain) {
        const uint8_t* p = CFDataGetBytePtr((CFDataRef)chain);
        const uint8_t* end = p + CFDataGetLength((CFDataRef)chain);
        const void* der[MAXC];
        size_t len[MAXC];
        int n = 0;
        uint32_t count = end - p >= 4 ? get_le32(p) : 0;
        p += 4;
        while (count-- && n < MAXC - K_APPLE_CA_COUNT && end - p >= 4) {
            const uint32_t l = get_le32(p);
            p += 4;
            if ((size_t)(end - p) < l) break;
            der[n] = p; len[n] = l; n++;
            p += l;
        }
        for (int i = 0; i < K_APPLE_CA_COUNT; i++) { der[n] = k_apple_ca[i]; len[n] = k_apple_ca_len[i]; n++; }
        if (n > K_APPLE_CA_COUNT) s = nfs_signer_from_key((SecKeyRef)key, der, len, n, err, en);
        else say(err, en, "The saved certificate is damaged. Import your .p12 file again.");
    } else if (st == errSecItemNotFound || st2 == errSecItemNotFound) {
        say(err, en, "No signing certificate. Import your .p12 file first.");
    } else {
        say(err, en, "Could not read the keychain (error %d).", (int)(st != errSecSuccess ? st : st2));
    }
    if (key) CFRelease(key);
    if (chain) CFRelease(chain);
    /* "Not found" is remembered; a locked keychain (before first unlock) is retried next time. */
    g_signer = s;
    g_loaded = s != NULL || st == errSecItemNotFound || st2 == errSecItemNotFound;
    return s;
}

int nfs_codesign_import_p12(const void* p12, size_t p12_len, const char* password, char* err, size_t en)
{
    CFStringRef pw = CFStringCreateWithCString(NULL, password ? password : "", kCFStringEncodingUTF8);
    const void* der[K_APPLE_CA_COUNT];
    for (int i = 0; i < K_APPLE_CA_COUNT; i++) der[i] = k_apple_ca[i];
    nfs_signer* s = nfs_signer_from_p12(p12, p12_len, pw, der, k_apple_ca_len, K_APPLE_CA_COUNT, err, en);
    if (pw) CFRelease(pw);
    if (!s) return -1;
    if (!key_matches(s)) {
        nfs_signer_free(s);
        return say(err, en, "The private key in this file does not match its certificate.");
    }
    if (nfs_signer_chain_count(s) < 2) {
        nfs_signer_free(s);
        return say(err, en, "This is not an Apple signing certificate. Export the one from SideStore, AltStore or Xcode.");
    }
    pthread_mutex_lock(&g_lock);
    const int rc = save(s, err, en);
    if (rc == 0) {
        nfs_signer_free(g_signer);
        g_signer = s;
        g_loaded = 1;
    } else {
        nfs_signer_free(s);
    }
    pthread_mutex_unlock(&g_lock);
    return rc;
}

int nfs_codesign_status(char* name, size_t name_len, char* team, size_t team_len)
{
    pthread_mutex_lock(&g_lock);
    const nfs_signer* s = load(NULL, 0);
    if (name && name_len) snprintf(name, name_len, "%s", s ? nfs_signer_name(s) : "");
    if (team && team_len) snprintf(team, team_len, "%s", s ? nfs_signer_team(s) : "");
    pthread_mutex_unlock(&g_lock);
    return s != NULL;
}

void nfs_codesign_forget(void)
{
    pthread_mutex_lock(&g_lock);
    delete_items();
    nfs_signer_free(g_signer);
    g_signer = NULL;
    g_loaded = 1;
    pthread_mutex_unlock(&g_lock);
}

/* The plist inside the app's embedded.mobileprovision (a CMS envelope around XML). */
static CFDictionaryRef read_profile(void)
{
    CFBundleRef bundle = CFBundleGetMainBundle();
    CFURLRef dir = bundle ? CFBundleCopyBundleURL(bundle) : NULL;
    char path[4096];
    const int ok = dir && CFURLGetFileSystemRepresentation(dir, true, (UInt8*)path, sizeof path - 32);
    if (dir) CFRelease(dir);
    if (!ok) return NULL;
    strcat(path, "/embedded.mobileprovision");
    FILE* f = fopen(path, "rb");
    if (!f) return NULL;
    uint8_t* buf = (uint8_t*)malloc(1 << 20);
    const size_t n = buf ? fread(buf, 1, 1 << 20, f) : 0;
    fclose(f);
    CFDictionaryRef plist = NULL;
    const uint8_t* a = n ? memmem(buf, n, "<?xml", 5) : NULL;
    const uint8_t* b = a ? memmem(a, n - (size_t)(a - buf), "</plist>", 8) : NULL;
    if (a && b) {
        CFDataRef xml = CFDataCreate(NULL, a, (CFIndex)(b + 8 - a));
        CFPropertyListRef p = CFPropertyListCreateWithData(NULL, xml, kCFPropertyListImmutable, NULL, NULL);
        CFRelease(xml);
        if (p && CFGetTypeID(p) == CFDictionaryGetTypeID()) plist = (CFDictionaryRef)p;
        else if (p) CFRelease(p);
    }
    free(buf);
    return plist;
}

int nfs_codesign_check_install(void)
{
    pthread_mutex_lock(&g_lock);
    const nfs_signer* s = load(NULL, 0);
    int result = 0;
    if (s) {
        CFDictionaryRef prof = read_profile();
        if (!prof) {
            result = -2;
        } else {
            size_t leaf_len = 0;
            const void* leaf = nfs_signer_chain_der(s, 0, &leaf_len);
            CFArrayRef certs = (CFArrayRef)CFDictionaryGetValue(prof, CFSTR("DeveloperCertificates"));
            for (CFIndex i = 0; certs && i < CFArrayGetCount(certs) && result != 2; i++) {
                CFDataRef c = (CFDataRef)CFArrayGetValueAtIndex(certs, i);
                if ((size_t)CFDataGetLength(c) == leaf_len && memcmp(CFDataGetBytePtr(c), leaf, leaf_len) == 0)
                    result = 2;
            }
            if (result != 2) {
                CFArrayRef teams = (CFArrayRef)CFDictionaryGetValue(prof, CFSTR("TeamIdentifier"));
                char team[64] = "";
                if (teams && CFArrayGetCount(teams) > 0)
                    CFStringGetCString((CFStringRef)CFArrayGetValueAtIndex(teams, 0), team, sizeof team,
                                       kCFStringEncodingUTF8);
                result = strcmp(team, nfs_signer_team(s)) == 0 ? 1 : -1;
            }
            CFRelease(prof);
        }
    }
    pthread_mutex_unlock(&g_lock);
    return result;
}

int nfs_codesign_sign_path(const char* path, char* err, unsigned long en)
{
    char ident[256];
    const char* base = strrchr(path, '/');
    base = base ? base + 1 : path;
    snprintf(ident, sizeof ident, "org.nfsrecomp.gen.%s", base);
    char* dot = strrchr(ident + 18, '.');
    if (dot) *dot = 0;

    FILE* f = fopen(path, "rb");
    if (!f) return say(err, en, "Could not open %s (%s).", base, strerror(errno));
    fseek(f, 0, SEEK_END);
    const long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t* data = size > 0 ? (uint8_t*)malloc((size_t)size) : NULL;
    const int read_ok = data && fread(data, 1, (size_t)size, f) == (size_t)size;
    fclose(f);
    if (!read_ok) { free(data); return say(err, en, "Could not read %s.", base); }
    size_t len = (size_t)size;

    pthread_mutex_lock(&g_lock);
    const nfs_signer* s = load(err, en);
    const int rc = s ? nfs_sign_macho(s, ident, &data, &len, err, en) : -1;
    pthread_mutex_unlock(&g_lock);
    if (rc != 0) { free(data); return -1; }

    char tmp[4096];
    snprintf(tmp, sizeof tmp, "%s.signing", path);
    f = fopen(tmp, "wb");
    const int write_ok = f && fwrite(data, 1, len, f) == len;
    if (f && fclose(f) != 0) { free(data); unlink(tmp); return say(err, en, "Could not write %s.", base); }
    free(data);
    if (!write_ok || rename(tmp, path) != 0) {
        unlink(tmp);
        return say(err, en, "Could not write %s (%s).", base, strerror(errno));
    }
    return 0;
}
