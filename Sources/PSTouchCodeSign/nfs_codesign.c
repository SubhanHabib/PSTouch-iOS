/* On-device code signing for generated arm64 Mach-O files. See nfs_codesign.h.
 *
 * Layout written (all big-endian, as in Apple's codesign):
 *   SuperBlob 0xfade0cc0 { CodeDirectory (slot 0), Requirements (slot 2), CMS (slot 0x10000) }
 *   CodeDirectory 0xfade0c02, version 0x20400, SHA-256, 4 KiB pages, special slots
 *     -1 (Info.plist, none: zeros) and -2 (requirements), team ID, exec segment = __TEXT.
 *   Requirements 0xfade0c01, empty set.
 *   CMS 0xfade0b01: detached PKCS#7 SignedData over the CodeDirectory, signed attributes
 *     contentType, signingTime, messageDigest and Apple's CDHash attributes
 *     1.2.840.113635.100.9.1 (plist of truncated hashes) and 100.9.2 (full SHA-256). */
#include "nfs_codesign.h"

#include <CommonCrypto/CommonDigest.h>
#include <Security/Security.h>
#include <mach-o/loader.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define PAGE_SHIFT_CS 12
#define PAGE_CS (1u << PAGE_SHIFT_CS)
#define VM_PAGE 0x4000ull
#define MAX_CHAIN 6

static int fail(char* err, size_t n, const char* fmt, ...)
{
    if (err && n) {
        va_list ap;
        va_start(ap, fmt);
        vsnprintf(err, n, fmt, ap);
        va_end(ap);
    }
    return -1;
}

/* ------------------------------------------------------------------------- */
/* byte buffer and DER writer                                                */
/* ------------------------------------------------------------------------- */

typedef struct { uint8_t* p; size_t n, cap; int oom; } bb;

static void bb_put(bb* b, const void* d, size_t n)
{
    if (b->oom) return;
    if (b->n + n > b->cap) {
        size_t cap = b->cap ? b->cap : 256;
        while (cap < b->n + n) cap *= 2;
        uint8_t* p = (uint8_t*)realloc(b->p, cap);
        if (!p) { b->oom = 1; return; }
        b->p = p;
        b->cap = cap;
    }
    if (n) memcpy(b->p + b->n, d, n);
    b->n += n;
}
static void bb_u8(bb* b, uint8_t v) { bb_put(b, &v, 1); }
static void bb_be32(bb* b, uint32_t v)
{
    const uint8_t d[4] = { (uint8_t)(v >> 24), (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v };
    bb_put(b, d, 4);
}
static void bb_be64(bb* b, uint64_t v) { bb_be32(b, (uint32_t)(v >> 32)); bb_be32(b, (uint32_t)v); }
static void bb_free(bb* b) { free(b->p); b->p = NULL; b->n = b->cap = 0; }

static void der_len(bb* b, size_t n)
{
    if (n < 0x80) bb_u8(b, (uint8_t)n);
    else if (n < 0x100) { bb_u8(b, 0x81); bb_u8(b, (uint8_t)n); }
    else if (n < 0x10000) { bb_u8(b, 0x82); bb_u8(b, (uint8_t)(n >> 8)); bb_u8(b, (uint8_t)n); }
    else { bb_u8(b, 0x83); bb_u8(b, (uint8_t)(n >> 16)); bb_u8(b, (uint8_t)(n >> 8)); bb_u8(b, (uint8_t)n); }
}
static void der(bb* b, uint8_t tag, const void* d, size_t n) { bb_u8(b, tag); der_len(b, n); bb_put(b, d, n); }
/* Wraps inner as one TLV appended to b, and frees inner. */
static void der_wrap(bb* b, uint8_t tag, bb* inner)
{
    if (inner->oom) b->oom = 1;
    der(b, tag, inner->p, inner->n);
    bb_free(inner);
}

static const uint8_t K_OID_SIGNED_DATA[] = { 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x07, 0x02 };
static const uint8_t K_OID_DATA[]        = { 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x07, 0x01 };
static const uint8_t K_OID_SHA256[]      = { 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01 };
static const uint8_t K_OID_CONTENT_TYPE[] = { 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x09, 0x03 };
static const uint8_t K_OID_MSG_DIGEST[]  = { 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x09, 0x04 };
static const uint8_t K_OID_SIGN_TIME[]   = { 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x09, 0x05 };
static const uint8_t K_OID_RSA[]         = { 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01 };
static const uint8_t K_OID_ECDSA_SHA256[] = { 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02 };
static const uint8_t K_OID_APPLE_CDHASHES[]  = { 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x63, 0x64, 0x09, 0x01 };
static const uint8_t K_OID_APPLE_CDHASHES2[] = { 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x63, 0x64, 0x09, 0x02 };
static const uint8_t K_OID_OU[] = { 0x55, 0x04, 0x0B };
static const uint8_t K_OID_CN[] = { 0x55, 0x04, 0x03 };

/* ------------------------------------------------------------------------- */
/* DER reader and certificate fields                                         */
/* ------------------------------------------------------------------------- */

typedef struct { const uint8_t* p; size_t n; } span;

static int der_next(const uint8_t** p, const uint8_t* end, uint8_t* tag, span* whole, span* content)
{
    const uint8_t* q = *p;
    if (end - q < 2) return -1;
    const uint8_t t = *q++;
    size_t len = *q++;
    if (len & 0x80) {
        int k = (int)(len & 0x7f);
        if (k == 0 || k > 4 || end - q < k) return -1;
        len = 0;
        while (k--) len = len << 8 | *q++;
    }
    if ((size_t)(end - q) < len) return -1;
    *tag = t;
    if (whole) { whole->p = *p; whole->n = (size_t)(q - *p) + len; }
    if (content) { content->p = q; content->n = len; }
    *p = q + len;
    return 0;
}

typedef struct {
    uint8_t* der;
    size_t len;
    span serial, issuer, subject;   /* whole TLVs inside der */
} cert;

static int cert_parse(cert* c)
{
    const uint8_t* p = c->der;
    const uint8_t* end = c->der + c->len;
    uint8_t tag;
    span body, tbs, x;
    if (der_next(&p, end, &tag, NULL, &body) || tag != 0x30) return -1;
    p = body.p;
    if (der_next(&p, body.p + body.n, &tag, NULL, &tbs) || tag != 0x30) return -1;
    p = tbs.p;
    end = tbs.p + tbs.n;
    if (der_next(&p, end, &tag, &x, NULL)) return -1;
    if (tag == 0xA0 && der_next(&p, end, &tag, &x, NULL)) return -1;   /* version */
    if (tag != 0x02) return -1;
    c->serial = x;
    if (der_next(&p, end, &tag, &x, NULL) || tag != 0x30) return -1;   /* signature algorithm */
    if (der_next(&p, end, &tag, &c->issuer, NULL) || tag != 0x30) return -1;
    if (der_next(&p, end, &tag, &x, NULL) || tag != 0x30) return -1;   /* validity */
    if (der_next(&p, end, &tag, &c->subject, NULL) || tag != 0x30) return -1;
    return 0;
}

/* Copies one attribute (by OID) of a Name into out. */
static void name_attr(span name, const uint8_t* oid, size_t oid_len, char* out, size_t outn)
{
    out[0] = 0;
    const uint8_t* p = name.p;
    uint8_t tag;
    span seq, set, atv, o, v;
    if (der_next(&p, name.p + name.n, &tag, NULL, &seq)) return;
    p = seq.p;
    while (p < seq.p + seq.n) {
        if (der_next(&p, seq.p + seq.n, &tag, NULL, &set)) return;
        const uint8_t* q = set.p;
        while (q < set.p + set.n) {
            if (der_next(&q, set.p + set.n, &tag, NULL, &atv)) return;
            const uint8_t* r = atv.p;
            if (der_next(&r, atv.p + atv.n, &tag, NULL, &o) || tag != 0x06) return;
            if (der_next(&r, atv.p + atv.n, &tag, NULL, &v)) return;
            if (o.n == oid_len && memcmp(o.p, oid, oid_len) == 0) {
                const size_t n = v.n < outn - 1 ? v.n : outn - 1;
                memcpy(out, v.p, n);
                out[n] = 0;
                return;
            }
        }
    }
}

static int span_eq(span a, span b) { return a.n == b.n && memcmp(a.p, b.p, a.n) == 0; }

/* ------------------------------------------------------------------------- */
/* signer                                                                    */
/* ------------------------------------------------------------------------- */

struct nfs_signer {
    SecKeyRef key;
    int ec;
    cert chain[MAX_CHAIN];   /* chain[0] is the leaf */
    int n_chain;
    char team[64];
    char name[256];
};

static int cert_add(cert* c, CFDataRef data)
{
    c->len = (size_t)CFDataGetLength(data);
    c->der = (uint8_t*)malloc(c->len);
    if (!c->der) return -1;
    memcpy(c->der, CFDataGetBytePtr(data), c->len);
    return cert_parse(c);
}

nfs_signer* nfs_signer_from_key(SecKeyRef key, const void* const* der, const size_t* len, int n,
                                char* err, size_t err_len)
{
    nfs_signer* s = (nfs_signer*)calloc(1, sizeof *s);
    cert pool[16];
    int n_pool = 0;
    memset(pool, 0, sizeof pool);
    if (!s) { fail(err, err_len, "Out of memory."); return NULL; }
    if (!key || n < 1) { fail(err, err_len, "No signing key or certificate."); goto bad; }
    s->key = (SecKeyRef)CFRetain(key);
    CFDictionaryRef attrs = SecKeyCopyAttributes(s->key);
    if (attrs) {
        CFTypeRef type = CFDictionaryGetValue(attrs, kSecAttrKeyType);
        s->ec = type && CFEqual(type, kSecAttrKeyTypeECSECPrimeRandom);
        CFRelease(attrs);
    }
    CFDataRef leaf = CFDataCreate(NULL, (const UInt8*)der[0], (CFIndex)len[0]);
    const int leaf_ok = leaf && cert_add(&s->chain[0], leaf) == 0;
    if (leaf) CFRelease(leaf);
    if (!leaf_ok) { fail(err, err_len, "Could not read the certificate."); goto bad; }
    s->n_chain = 1;
    /* Candidate intermediates and roots, in the order given. */
    for (int i = 1; i < n && n_pool < 16; i++) {
        CFDataRef d = CFDataCreate(NULL, (const UInt8*)der[i], (CFIndex)len[i]);
        if (d && cert_add(&pool[n_pool], d) == 0) n_pool++;
        else if (pool[n_pool].der) { free(pool[n_pool].der); pool[n_pool].der = NULL; }
        if (d) CFRelease(d);
    }
    /* Walk issuer -> subject up to a self-signed root. */
    while (s->n_chain < MAX_CHAIN) {
        const cert* top = &s->chain[s->n_chain - 1];
        if (span_eq(top->issuer, top->subject)) break;
        int found = -1;
        for (int i = 0; i < n_pool && found < 0; i++)
            if (pool[i].der && span_eq(pool[i].subject, top->issuer)) found = i;
        if (found < 0) break;
        s->chain[s->n_chain++] = pool[found];
        pool[found].der = NULL;   /* moved */
    }
    name_attr(s->chain[0].subject, K_OID_OU, sizeof K_OID_OU, s->team, sizeof s->team);
    name_attr(s->chain[0].subject, K_OID_CN, sizeof K_OID_CN, s->name, sizeof s->name);
    for (int i = 0; i < n_pool; i++) free(pool[i].der);
    return s;
bad:
    for (int i = 0; i < n_pool; i++) free(pool[i].der);
    nfs_signer_free(s);
    return NULL;
}

nfs_signer* nfs_signer_from_p12(const void* p12, size_t p12_len, CFStringRef password,
                                const void* const* extra_der, const size_t* extra_len, int n_extra,
                                char* err, size_t err_len)
{
    enum { MAXC = 24 };
    nfs_signer* s = NULL;
    CFArrayRef items = NULL;
    SecKeyRef key = NULL;
    CFDataRef owned[MAXC];
    const void* der[MAXC];
    size_t len[MAXC];
    int n = 0, n_owned = 0;
    CFDataRef blob = CFDataCreate(NULL, (const UInt8*)p12, (CFIndex)p12_len);
    CFMutableDictionaryRef opts = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks,
                                                            &kCFTypeDictionaryValueCallBacks);
    if (!blob || !opts) { fail(err, err_len, "Out of memory."); goto done; }
    CFDictionarySetValue(opts, kSecImportExportPassphrase, password ? password : CFSTR(""));
    if (__builtin_available(macOS 15.0, iOS 18.0, *))
        CFDictionarySetValue(opts, kSecImportToMemoryOnly, kCFBooleanTrue);
    const OSStatus st = SecPKCS12Import(blob, opts, &items);
    if (st == errSecAuthFailed || st == errSecPkcs12VerifyFailure) {
        fail(err, err_len, "Wrong password for the certificate file.");
        goto done;
    }
    if (st != errSecSuccess || !items || CFArrayGetCount(items) < 1) {
        fail(err, err_len, "Could not read the certificate file (error %d).", (int)st);
        goto done;
    }
    CFDictionaryRef item = (CFDictionaryRef)CFArrayGetValueAtIndex(items, 0);
    SecIdentityRef ident = (SecIdentityRef)CFDictionaryGetValue(item, kSecImportItemIdentity);
    if (!ident) { fail(err, err_len, "The certificate file has no private key."); goto done; }
    if (SecIdentityCopyPrivateKey(ident, &key) != errSecSuccess || !key) {
        fail(err, err_len, "Could not use the private key.");
        goto done;
    }
    SecCertificateRef leaf = NULL;
    if (SecIdentityCopyCertificate(ident, &leaf) != errSecSuccess || !leaf) {
        fail(err, err_len, "The certificate file has no certificate.");
        goto done;
    }
    owned[n_owned] = SecCertificateCopyData(leaf);
    CFRelease(leaf);
    if (!owned[n_owned]) { fail(err, err_len, "Could not read the certificate."); goto done; }
    der[n] = CFDataGetBytePtr(owned[n_owned]); len[n] = (size_t)CFDataGetLength(owned[n_owned]); n++; n_owned++;
    CFArrayRef p12_chain = (CFArrayRef)CFDictionaryGetValue(item, kSecImportItemCertChain);
    for (CFIndex i = 0; p12_chain && i < CFArrayGetCount(p12_chain) && n < MAXC; i++) {
        CFDataRef d = SecCertificateCopyData((SecCertificateRef)CFArrayGetValueAtIndex(p12_chain, i));
        if (!d) continue;
        owned[n_owned++] = d;
        der[n] = CFDataGetBytePtr(d); len[n] = (size_t)CFDataGetLength(d); n++;
    }
    for (int i = 0; i < n_extra && n < MAXC; i++) { der[n] = extra_der[i]; len[n] = extra_len[i]; n++; }
    s = nfs_signer_from_key(key, der, len, n, err, err_len);
done:
    for (int i = 0; i < n_owned; i++) CFRelease(owned[i]);
    if (key) CFRelease(key);
    if (items) CFRelease(items);
    if (opts) CFRelease(opts);
    if (blob) CFRelease(blob);
    return s;
}

SecKeyRef nfs_signer_key(const nfs_signer* s) { return s->key; }
int nfs_signer_chain_count(const nfs_signer* s) { return s->n_chain; }
const void* nfs_signer_chain_der(const nfs_signer* s, int i, size_t* len)
{
    if (i < 0 || i >= s->n_chain) { *len = 0; return NULL; }
    *len = s->chain[i].len;
    return s->chain[i].der;
}

const char* nfs_signer_team(const nfs_signer* s) { return s->team; }
const char* nfs_signer_name(const nfs_signer* s) { return s->name; }

void nfs_signer_free(nfs_signer* s)
{
    if (!s) return;
    if (s->key) CFRelease(s->key);
    for (int i = 0; i < s->n_chain; i++) free(s->chain[i].der);
    free(s);
}

/* ------------------------------------------------------------------------- */
/* Mach-O                                                                    */
/* ------------------------------------------------------------------------- */

typedef struct {
    size_t sig_cmd;        /* offset of the linkedit_data_command */
    size_t linkedit_cmd;   /* offset of __LINKEDIT's segment_command_64 */
    uint64_t text_off, text_size;
    uint32_t dataoff;
} macho;

static int macho_parse(const uint8_t* d, size_t n, macho* m, char* err, size_t en)
{
    struct mach_header_64 h;
    memset(m, 0, sizeof *m);
    if (n < sizeof h) return fail(err, en, "Not a Mach-O file.");
    memcpy(&h, d, sizeof h);
    if (h.magic != MH_MAGIC_64 || h.cputype != CPU_TYPE_ARM64)
        return fail(err, en, "Not a thin arm64 Mach-O file.");
    if (sizeof h + (uint64_t)h.sizeofcmds > n) return fail(err, en, "Broken Mach-O header.");
    size_t off = sizeof h;
    int have_text = 0;
    for (uint32_t i = 0; i < h.ncmds; i++) {
        struct load_command lc;
        if (off + sizeof lc > sizeof h + h.sizeofcmds) return fail(err, en, "Broken load commands.");
        memcpy(&lc, d + off, sizeof lc);
        if (lc.cmdsize < sizeof lc || off + lc.cmdsize > sizeof h + h.sizeofcmds)
            return fail(err, en, "Broken load commands.");
        if (lc.cmd == LC_SEGMENT_64) {
            struct segment_command_64 sc;
            memcpy(&sc, d + off, sizeof sc);
            if (strncmp(sc.segname, "__TEXT", 16) == 0) {
                m->text_off = sc.fileoff;
                m->text_size = sc.filesize;
                have_text = 1;
            } else if (strncmp(sc.segname, "__LINKEDIT", 16) == 0) {
                m->linkedit_cmd = off;
            }
        } else if (lc.cmd == LC_CODE_SIGNATURE) {
            struct linkedit_data_command ld;
            memcpy(&ld, d + off, sizeof ld);
            m->sig_cmd = off;
            m->dataoff = ld.dataoff;
        }
        off += lc.cmdsize;
    }
    if (!have_text || !m->linkedit_cmd) return fail(err, en, "No __TEXT or __LINKEDIT segment.");
    if (!m->sig_cmd) return fail(err, en, "No LC_CODE_SIGNATURE (link with -Wl,-adhoc_codesign).");
    struct segment_command_64 le;
    memcpy(&le, d + m->linkedit_cmd, sizeof le);
    if (m->dataoff < le.fileoff || m->dataoff > n || (m->dataoff & 15))
        return fail(err, en, "The code signature is not at the end of __LINKEDIT.");
    return 0;
}

/* Sets the signature size to sig_size, resizing the file and __LINKEDIT. */
static int macho_set_sig_size(uint8_t** d, size_t* n, const macho* m, uint32_t sig_size)
{
    const size_t total = (size_t)m->dataoff + sig_size;
    uint8_t* p = (uint8_t*)realloc(*d, total);
    if (!p) return -1;
    memset(p + m->dataoff, 0, sig_size);
    struct linkedit_data_command ld;
    memcpy(&ld, p + m->sig_cmd, sizeof ld);
    ld.datasize = sig_size;
    memcpy(p + m->sig_cmd, &ld, sizeof ld);
    struct segment_command_64 le;
    memcpy(&le, p + m->linkedit_cmd, sizeof le);
    le.filesize = total - le.fileoff;
    le.vmsize = (le.filesize + VM_PAGE - 1) & ~(VM_PAGE - 1);
    memcpy(p + m->linkedit_cmd, &le, sizeof le);
    *d = p;
    *n = total;
    return 0;
}

/* ------------------------------------------------------------------------- */
/* blobs                                                                     */
/* ------------------------------------------------------------------------- */

static const uint8_t EMPTY_REQUIREMENTS[12] = { 0xfa, 0xde, 0x0c, 0x01, 0, 0, 0, 12, 0, 0, 0, 0 };

static void code_directory(bb* cd, const uint8_t* d, uint32_t code_limit, const macho* m,
                           const char* ident, const char* team)
{
    const uint32_t n_special = 2;
    const uint32_t n_slots = (code_limit + PAGE_CS - 1) / PAGE_CS;
    const uint32_t ident_off = 88;
    const uint32_t team_off = team[0] ? ident_off + (uint32_t)strlen(ident) + 1 : 0;
    const uint32_t hash_off = (team[0] ? team_off + (uint32_t)strlen(team) + 1 : ident_off + (uint32_t)strlen(ident) + 1)
                              + n_special * CC_SHA256_DIGEST_LENGTH;
    const uint32_t length = hash_off + n_slots * CC_SHA256_DIGEST_LENGTH;

    bb_be32(cd, 0xfade0c02);       /* magic */
    bb_be32(cd, length);
    bb_be32(cd, 0x20400);          /* version */
    bb_be32(cd, 0);                /* flags */
    bb_be32(cd, hash_off);
    bb_be32(cd, ident_off);
    bb_be32(cd, n_special);
    bb_be32(cd, n_slots);
    bb_be32(cd, code_limit);
    bb_u8(cd, CC_SHA256_DIGEST_LENGTH);  /* hashSize */
    bb_u8(cd, 2);                  /* hashType: SHA-256 */
    bb_u8(cd, 0);                  /* platform */
    bb_u8(cd, PAGE_SHIFT_CS);      /* pageSize */
    bb_be32(cd, 0);                /* spare2 */
    bb_be32(cd, 0);                /* scatterOffset */
    bb_be32(cd, team_off);
    bb_be32(cd, 0);                /* spare3 */
    bb_be64(cd, 0);                /* codeLimit64 */
    bb_be64(cd, m->text_off);      /* execSegBase */
    bb_be64(cd, m->text_size);     /* execSegLimit */
    bb_be64(cd, 0);                /* execSegFlags: not a main binary */
    bb_put(cd, ident, strlen(ident) + 1);
    if (team[0]) bb_put(cd, team, strlen(team) + 1);

    uint8_t h[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(EMPTY_REQUIREMENTS, sizeof EMPTY_REQUIREMENTS, h);
    bb_put(cd, h, sizeof h);       /* slot -2: requirements */
    memset(h, 0, sizeof h);
    bb_put(cd, h, sizeof h);       /* slot -1: Info.plist (none) */
    for (uint32_t i = 0; i < n_slots; i++) {
        const uint32_t start = i * PAGE_CS;
        const uint32_t len = code_limit - start < PAGE_CS ? code_limit - start : PAGE_CS;
        CC_SHA256(d + start, len, h);
        bb_put(cd, h, sizeof h);
    }
}

static void attribute(bb* out, const uint8_t* oid, size_t oid_len, bb* value)
{
    bb set = {0}, seq = {0};
    der_wrap(&set, 0x31, value);
    der(&seq, 0x06, oid, oid_len);
    bb_put(&seq, set.p, set.n);
    if (set.oom) seq.oom = 1;
    bb_free(&set);
    der_wrap(out, 0x30, &seq);
}

static int cmp_der(const void* a, const void* b)
{
    const bb* x = (const bb*)a;
    const bb* y = (const bb*)b;
    const size_t n = x->n < y->n ? x->n : y->n;
    const int c = memcmp(x->p, y->p, n);
    return c ? c : (x->n > y->n) - (x->n < y->n);
}

static int cms_signature(const nfs_signer* s, const bb* cd, bb* out, char* err, size_t en)
{
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(cd->p, (CC_LONG)cd->n, digest);

    /* signed attributes, each one encoded on its own, then sorted (DER SET OF) */
    bb attrs[5];
    memset(attrs, 0, sizeof attrs);
    bb v = {0};
    der(&v, 0x06, K_OID_DATA, sizeof K_OID_DATA);
    attribute(&attrs[0], K_OID_CONTENT_TYPE, sizeof K_OID_CONTENT_TYPE, &v);

    char t[16];
    const time_t now = time(NULL);
    struct tm g;
    gmtime_r(&now, &g);
    strftime(t, sizeof t, "%y%m%d%H%M%SZ", &g);
    der(&v, 0x17, t, strlen(t));
    attribute(&attrs[1], K_OID_SIGN_TIME, sizeof K_OID_SIGN_TIME, &v);

    der(&v, 0x04, digest, sizeof digest);
    attribute(&attrs[2], K_OID_MSG_DIGEST, sizeof K_OID_MSG_DIGEST, &v);

    /* 100.9.1: XML plist { cdhashes = [ <first 20 bytes of the CD hash> ] } */
    CFDataRef trunc = CFDataCreate(NULL, digest, 20);
    CFArrayRef arr = CFArrayCreate(NULL, (const void**)&trunc, 1, &kCFTypeArrayCallBacks);
    const void* k = CFSTR("cdhashes");
    CFDictionaryRef dict = CFDictionaryCreate(NULL, &k, (const void**)&arr, 1, &kCFTypeDictionaryKeyCallBacks,
                                              &kCFTypeDictionaryValueCallBacks);
    CFDataRef plist = CFPropertyListCreateData(NULL, dict, kCFPropertyListXMLFormat_v1_0, 0, NULL);
    CFRelease(dict);
    CFRelease(arr);
    CFRelease(trunc);
    if (!plist) return fail(err, en, "Could not make the CDHash list.");
    der(&v, 0x04, CFDataGetBytePtr(plist), (size_t)CFDataGetLength(plist));
    CFRelease(plist);
    attribute(&attrs[3], K_OID_APPLE_CDHASHES, sizeof K_OID_APPLE_CDHASHES, &v);

    /* 100.9.2: SEQUENCE { sha256, OCTET STRING full hash } */
    bb pair = {0};
    der(&pair, 0x06, K_OID_SHA256, sizeof K_OID_SHA256);
    der(&pair, 0x04, digest, sizeof digest);
    der_wrap(&v, 0x30, &pair);
    attribute(&attrs[4], K_OID_APPLE_CDHASHES2, sizeof K_OID_APPLE_CDHASHES2, &v);

    qsort(attrs, 5, sizeof attrs[0], cmp_der);
    bb attr_body = {0};
    for (int i = 0; i < 5; i++) {
        if (attrs[i].oom) attr_body.oom = 1;
        bb_put(&attr_body, attrs[i].p, attrs[i].n);
        bb_free(&attrs[i]);
    }
    bb tbs = {0};
    der(&tbs, 0x31, attr_body.p, attr_body.n);   /* what gets signed: the SET form */
    if (attr_body.oom || tbs.oom) { bb_free(&attr_body); bb_free(&tbs); return fail(err, en, "Out of memory."); }

    CFDataRef msg = CFDataCreate(NULL, tbs.p, (CFIndex)tbs.n);
    bb_free(&tbs);
    CFErrorRef cferr = NULL;
    CFDataRef sig = SecKeyCreateSignature(s->key, s->ec ? kSecKeyAlgorithmECDSASignatureMessageX962SHA256
                                                        : kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256,
                                          msg, &cferr);
    CFRelease(msg);
    if (!sig) {
        const long code = cferr ? (long)CFErrorGetCode(cferr) : 0;
        if (cferr) CFRelease(cferr);
        bb_free(&attr_body);
        return fail(err, en, "Signing failed (error %ld).", code);
    }

    /* SignerInfo */
    const cert* leaf = &s->chain[0];
    bb si = {0}, x = {0}, alg = {0};
    der(&si, 0x02, "\x01", 1);
    bb_put(&x, leaf->issuer.p, leaf->issuer.n);
    bb_put(&x, leaf->serial.p, leaf->serial.n);
    der_wrap(&si, 0x30, &x);                       /* IssuerAndSerialNumber */
    der(&alg, 0x06, K_OID_SHA256, sizeof K_OID_SHA256);
    der_wrap(&si, 0x30, &alg);                     /* digestAlgorithm */
    der(&si, 0xA0, attr_body.p, attr_body.n);      /* [0] signedAttrs */
    bb_free(&attr_body);
    if (s->ec) {
        der(&alg, 0x06, K_OID_ECDSA_SHA256, sizeof K_OID_ECDSA_SHA256);
    } else {
        der(&alg, 0x06, K_OID_RSA, sizeof K_OID_RSA);
        der(&alg, 0x05, NULL, 0);
    }
    der_wrap(&si, 0x30, &alg);                     /* signatureAlgorithm */
    der(&si, 0x04, CFDataGetBytePtr(sig), (size_t)CFDataGetLength(sig));
    CFRelease(sig);

    /* SignedData */
    bb sd = {0}, set = {0}, certs = {0}, sis = {0};
    der(&sd, 0x02, "\x01", 1);
    der(&alg, 0x06, K_OID_SHA256, sizeof K_OID_SHA256);
    der_wrap(&set, 0x30, &alg);
    der_wrap(&sd, 0x31, &set);                     /* digestAlgorithms */
    der(&x, 0x06, K_OID_DATA, sizeof K_OID_DATA);
    der_wrap(&sd, 0x30, &x);                       /* encapContentInfo, detached */
    for (int i = 0; i < s->n_chain; i++) bb_put(&certs, s->chain[i].der, s->chain[i].len);
    der_wrap(&sd, 0xA0, &certs);                   /* [0] certificates */
    der_wrap(&sis, 0x30, &si);
    der_wrap(&sd, 0x31, &sis);                     /* signerInfos */

    bb ci = {0}, wrap = {0};
    der(&ci, 0x06, K_OID_SIGNED_DATA, sizeof K_OID_SIGNED_DATA);
    der_wrap(&wrap, 0x30, &sd);
    der_wrap(&ci, 0xA0, &wrap);
    der_wrap(out, 0x30, &ci);
    return out->oom ? fail(err, en, "Out of memory.") : 0;
}

static __thread char g_cdhash[41];
const char* nfs_sign_last_cdhash(void) { return g_cdhash; }

int nfs_sign_macho(const nfs_signer* s, const char* identifier, uint8_t** data, size_t* len,
                   char* err, size_t en)
{
    macho m;
    if (macho_parse(*data, *len, &m, err, en) != 0) return -1;
    if ((uint64_t)m.dataoff >= 0xffffffffull) return fail(err, en, "File too large to sign.");

    size_t certs = 0;
    for (int i = 0; i < s->n_chain; i++) certs += s->chain[i].len;
    uint32_t reserve = (uint32_t)(certs + 6000);
    for (int attempt = 0; attempt < 3; attempt++, reserve *= 2) {
        const uint32_t cd_estimate = 88 + (uint32_t)strlen(identifier) + 1 + (uint32_t)strlen(s->team) + 1
                                     + (2 + (m.dataoff + PAGE_CS - 1) / PAGE_CS) * CC_SHA256_DIGEST_LENGTH;
        const uint32_t sig_size = (12 + 3 * 8 + cd_estimate + sizeof EMPTY_REQUIREMENTS + 8 + reserve + 15) & ~15u;
        if (macho_set_sig_size(data, len, &m, sig_size) != 0) return fail(err, en, "Out of memory.");

        bb cd = {0}, cms = {0};
        code_directory(&cd, *data, m.dataoff, &m, identifier, s->team);
        if (cd.oom) { bb_free(&cd); return fail(err, en, "Out of memory."); }
        if (cms_signature(s, &cd, &cms, err, en) != 0) { bb_free(&cd); bb_free(&cms); return -1; }

        const uint32_t cd_off = 12 + 3 * 8;
        const uint32_t req_off = cd_off + (uint32_t)cd.n;
        const uint32_t cms_off = req_off + (uint32_t)sizeof EMPTY_REQUIREMENTS;
        const uint32_t total = cms_off + 8 + (uint32_t)cms.n;
        if (total <= sig_size) {
            bb sb = {0};
            bb_be32(&sb, 0xfade0cc0);
            bb_be32(&sb, total);
            bb_be32(&sb, 3);
            bb_be32(&sb, 0);       bb_be32(&sb, cd_off);    /* CSSLOT_CODEDIRECTORY */
            bb_be32(&sb, 2);       bb_be32(&sb, req_off);   /* CSSLOT_REQUIREMENTS */
            bb_be32(&sb, 0x10000); bb_be32(&sb, cms_off);   /* CSSLOT_SIGNATURESLOT */
            bb_put(&sb, cd.p, cd.n);
            bb_put(&sb, EMPTY_REQUIREMENTS, sizeof EMPTY_REQUIREMENTS);
            bb_be32(&sb, 0xfade0b01);
            bb_be32(&sb, 8 + (uint32_t)cms.n);
            bb_put(&sb, cms.p, cms.n);
            const int ok = !sb.oom && sb.n == total;
            if (ok) memcpy(*data + m.dataoff, sb.p, sb.n);
            uint8_t h[CC_SHA256_DIGEST_LENGTH];
            CC_SHA256(cd.p, (CC_LONG)cd.n, h);
            for (int i = 0; i < 20; i++) snprintf(g_cdhash + 2 * i, 3, "%02x", h[i]);
            bb_free(&sb);
            bb_free(&cd);
            bb_free(&cms);
            return ok ? 0 : fail(err, en, "Out of memory.");
        }
        bb_free(&cd);
        bb_free(&cms);
    }
    return fail(err, en, "The signature did not fit.");
}
