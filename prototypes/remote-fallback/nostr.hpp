// What passing two messages through Nostr relays needs, over OpenSSL 3 alone: BIP-340's signature, which every event
// must have though here it proves nothing, as its key is thrown away, and AES-256-GCM for what the event carries.
#pragma once
#include <openssl/bn.h>
#include <openssl/ec.h>
#include <openssl/evp.h>
#include <openssl/hmac.h>
#include <openssl/obj_mac.h>
#include <openssl/rand.h>
#include <openssl/sha.h>
#include <optional>
#include <stdexcept>
#include <string>
using Bytes = std::string;
inline Bytes sha256(const Bytes& m) { Bytes o(32, 0); SHA256((const unsigned char*)m.data(), m.size(), (unsigned char*)o.data()); return o; }
inline Bytes hmac(const Bytes& k, const Bytes& m) { Bytes o(32, 0); unsigned n; HMAC(EVP_sha256(), k.data(), k.size(), (const unsigned char*)m.data(), m.size(), (unsigned char*)o.data(), &n); return o; }
inline Bytes randomBytes(int n) { Bytes o(n, 0); if (RAND_bytes((unsigned char*)o.data(), n) != 1) throw std::runtime_error("no random"); return o; }
inline std::string hex(const Bytes& b) { std::string s; char c[3]; for (unsigned char x : b) { snprintf(c, 3, "%02x", x); s += c; } return s; }
inline Bytes unhex(const std::string& s) { Bytes o; for (size_t i = 0; i + 1 < s.size(); i += 2) o += (char)std::stoi(s.substr(i, 2), nullptr, 16); return o; }
inline std::string base64(const Bytes& b) { std::string o(4 * ((b.size() + 2) / 3) + 1, 0); o.resize(EVP_EncodeBlock((unsigned char*)o.data(), (const unsigned char*)b.data(), b.size())); return o; }
inline std::optional<Bytes> unbase64(const std::string& s) { if (s.empty() || s.size() % 4) return {}; Bytes o(s.size() / 4 * 3, 0); int n = EVP_DecodeBlock((unsigned char*)o.data(), (const unsigned char*)s.data(), s.size()); if (n < 0) return {}; o.resize(n - (s[s.size() - 1] == '=') - (s[s.size() - 2] == '=')); return o; }

struct Schnorr {
    EC_GROUP* g = EC_GROUP_new_by_curve_name(NID_secp256k1); BN_CTX* c = BN_CTX_new(); BIGNUM* n = BN_new();
    Schnorr() { EC_GROUP_get_order(g, n, c); }
    static Bytes b32(const BIGNUM* x) { Bytes o(32, 0); BN_bn2binpad(x, (unsigned char*)o.data(), 32); return o; }
    static BIGNUM* bn(const Bytes& b) { return BN_bin2bn((const unsigned char*)b.data(), b.size(), nullptr); }
    static Bytes tagged(const Bytes& tag, const Bytes& m) { return sha256(sha256(tag) + sha256(tag) + m); }
    // The x of k*G; k becomes n - k where the y is odd
    Bytes point(BIGNUM* k) { EC_POINT* p = EC_POINT_new(g); BIGNUM *x = BN_new(), *y = BN_new(); EC_POINT_mul(g, p, k, nullptr, nullptr, c); EC_POINT_get_affine_coordinates(g, p, x, y, c); if (BN_is_odd(y)) BN_sub(k, n, k); Bytes o = b32(x); BN_free(x); BN_free(y); EC_POINT_free(p); return o; }
    // {public key, signature} of a 32-byte message
    std::pair<Bytes, Bytes> sign(const Bytes& secret, const Bytes& message, const Bytes& aux) {
        BIGNUM* d = bn(secret); Bytes P = point(d), t = b32(d), a = tagged("BIP0340/aux", aux); for (int i = 0; i < 32; i++) t[i] ^= a[i];
        BIGNUM* k = bn(tagged("BIP0340/nonce", t + P + message)); BN_mod(k, k, n, c); Bytes R = point(k);
        BIGNUM* e = bn(tagged("BIP0340/challenge", R + P + message)); BN_mod_mul(e, e, d, n, c); BN_mod_add(e, e, k, n, c); Bytes s = R + b32(e); BN_free(d); BN_free(k); BN_free(e); return {P, s}; }
};

// nonce(12) + text + tag(16), bound to where it was sent
inline Bytes seal(const Bytes& key, const Bytes& text, const Bytes& bound) {
    Bytes iv = randomBytes(12), o(text.size(), 0), tag(16, 0); int n; auto* x = EVP_CIPHER_CTX_new(); auto u = [](const Bytes& b) { return (const unsigned char*)b.data(); };
    EVP_EncryptInit_ex(x, EVP_aes_256_gcm(), nullptr, u(key), u(iv)); EVP_EncryptUpdate(x, nullptr, &n, u(bound), bound.size()); EVP_EncryptUpdate(x, (unsigned char*)o.data(), &n, u(text), text.size());
    EVP_EncryptFinal_ex(x, (unsigned char*)o.data() + n, &n); EVP_CIPHER_CTX_ctrl(x, EVP_CTRL_GCM_GET_TAG, 16, tag.data()); EVP_CIPHER_CTX_free(x); return iv + o + tag; }
inline std::optional<Bytes> unseal(const Bytes& key, const Bytes& sealed, const Bytes& bound) {
    if (sealed.size() < 28) return {}; Bytes iv = sealed.substr(0, 12), text = sealed.substr(12, sealed.size() - 28), tag = sealed.substr(sealed.size() - 16), o(text.size(), 0); int n; auto* x = EVP_CIPHER_CTX_new(); auto u = [](const Bytes& b) { return (const unsigned char*)b.data(); };
    EVP_DecryptInit_ex(x, EVP_aes_256_gcm(), nullptr, u(key), u(iv)); EVP_DecryptUpdate(x, nullptr, &n, u(bound), bound.size()); EVP_DecryptUpdate(x, (unsigned char*)o.data(), &n, u(text), text.size());
    EVP_CIPHER_CTX_ctrl(x, EVP_CTRL_GCM_SET_TAG, 16, tag.data()); bool ok = EVP_DecryptFinal_ex(x, (unsigned char*)o.data() + n, &n) > 0; EVP_CIPHER_CTX_free(x); return ok ? std::optional(o) : std::nullopt; }
