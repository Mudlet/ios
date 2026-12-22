// Prototype of the introduction through Nostr relays when a phone cannot reach the PC directly (docs/remote-direct.md),
// not product code.
//   fallback test
//   fallback pc <cert.pem> <key.pem> <secret> <seconds> <relay>...
//   fallback phone <fingerprint> <secret> <relay>...
// Env: PROXY=host:port, CA=<pem file>, STUN=host:port, AGE=<seconds the phone's clock is behind>, IDLE_LOG=1
#include "nostr.hpp"
#include <openssl/err.h>
#include <rtc/rtc.hpp>
#include <chrono>
#include <condition_variable>
#include <fstream>
#include <iostream>
#include <map>
#include <mutex>
#include <set>
#include <sstream>
#include <thread>
using namespace std;
using Clock = chrono::steady_clock;
static mutex out; static auto t0 = Clock::now();
static void log(string s) { lock_guard l(out); cout << chrono::duration_cast<chrono::milliseconds>(Clock::now() - t0).count() << " ms  " << s << endl; }
static string env(const char* n) { auto* v = getenv(n); return v ? v : ""; }
static string slurp(string p) { ifstream f(p); stringstream s; s << f.rdbuf(); return s.str(); }
static string upper(string s) { for (char& c : s) c = toupper(c); return s; }
static string letters(int n) { string s; for (unsigned char c : randomBytes(n)) s += "abcdefghijklmnopqrstuvwxyz234567"[c % 32]; return s; }
static string mac(string k, string m) { return hex(hmac(k, m)); }
// As the direct way's
static string phonePwd(string k, string u) { return mac(k, "mudlet-ice-phone\n" + u).substr(0, 32); }
static string pcPwd(string k, string u) { return mac(k, "mudlet-ice-pc\n" + u).substr(0, 32); }
static string proof(string k, string n, string a, string b) { return mac(k, "mudlet-remote-2\n" + n + "\n" + a + "\n" + b); }
static string sdp(string u, string p, string fp, string setup, string cands) { return "v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\ns=-\r\nt=0 0\r\na=group:BUNDLE 0\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\nc=IN IP4 0.0.0.0\r\na=mid:0\r\na=setup:" + setup + "\r\na=ice-ufrag:" + u + "\r\na=ice-pwd:" + p + "\r\na=fingerprint:sha-256 " + fp + "\r\na=sctp-port:5000\r\na=max-message-size:262144\r\n" + cands + "a=end-of-candidates\r\n"; }

static const int KIND = 25050; static const size_t PAD = 1024, MAX = 4096; static const long FRESH = 120;
static long now() { return time(nullptr); }
// to "phone" or "pc"; another each day, so a relay cannot follow a pairing by it for long
static string topic(string k, string to, long day) { return mac(k, "mudlet-topic\n" + to + "\n" + to_string(day)); }
static Bytes key(string k, string to) { return hmac(k, "mudlet-seal\n" + to); }
static string plain(string u, const vector<string>& cands) { string s = to_string(now() - (env("AGE").empty() ? 0 : stol(env("AGE")))) + "\n" + u + "\n"; for (auto& c : cands) if (s.size() + c.size() < 3000) s += c + "\n"; s.resize((s.size() / PAD + 1) * PAD, ' '); return s; }
struct Said { long time; string u, cands; };
static optional<Said> read(const Bytes& b) { stringstream s(b); Said r; string l; getline(s, l); r.time = atol(l.c_str()); getline(s, r.u); while (getline(s, l) && l.rfind("a=candidate:", 0) == 0) r.cands += l + "\r\n"; if (r.u.size() < 16) return {}; return r; }

static string event(string t, const Bytes& sealed) { Schnorr s; Bytes sk = randomBytes(32); string at = to_string(now() - (env("AGE").empty() ? 0 : stol(env("AGE")))), content = base64(sealed), tags = "[[\"x\",\"" + t + "\"]]"; Bytes pk = s.sign(sk, Bytes(32, 0), Bytes(32, 0)).first; string pub = hex(pk);
    Bytes id = sha256("[0,\"" + pub + "\"," + at + "," + to_string(KIND) + "," + tags + ",\"" + content + "\"]");
    return "[\"EVENT\",{\"id\":\"" + hex(id) + "\",\"pubkey\":\"" + pub + "\",\"created_at\":" + at + ",\"kind\":" + to_string(KIND) + ",\"tags\":" + tags + ",\"content\":\"" + content + "\",\"sig\":\"" + hex(s.sign(sk, id, randomBytes(32)).second) + "\"}]"; }
static string member(const string& j, string k) { auto a = j.find("\"" + k + "\":\""); if (a == string::npos) return ""; a += k.size() + 4; return j.substr(a, j.find('"', a) - a); }

struct Relays { vector<shared_ptr<rtc::WebSocket>> all; function<void(string relay, Bytes)> heard; string k, me;
    void open(vector<string> urls, function<void(rtc::WebSocket&)> ready) { for (auto url : urls) { rtc::WebSocketConfiguration c; if (auto p = env("PROXY"); p.size()) c.proxyServer.emplace(rtc::ProxyServer::Type::Http, p.substr(0, p.find(':')), stoi(p.substr(p.find(':') + 1))); if (env("CA").size()) c.caCertificatePemFile = env("CA"); c.maxMessageSize = 65536; c.pingInterval = chrono::seconds(30);
            auto w = make_shared<rtc::WebSocket>(c); all.push_back(w); weak_ptr<rtc::WebSocket> ww = w;
            w->onOpen([=, this] { log(url + " open"); auto w = ww.lock(); long d = now() / 86400; string f; for (long x : {d - 1, d, d + 1}) f += (f.empty() ? "\"" : ",\"") + topic(k, me, x) + "\""; w->send("[\"REQ\",\"m\",{\"kinds\":[" + to_string(KIND) + "],\"#x\":[" + f + "],\"limit\":0}]"); ready(*w); });
            w->onError([=](string e) { log(url + " error: " + e); }); w->onClosed([=] { log(url + " closed"); });
            w->onMessage([=, this](auto m) { auto* s = get_if<string>(&m); if (!s) return; if (s->rfind("[\"EVENT\"", 0) != 0) { log(url + " says " + s->substr(0, 160)); return; } if (s->size() > 2 * MAX) return; auto b = unbase64(member(*s, "content")); if (!b) return; auto p = unseal(key(k, me), *b, me); if (!p) { log(url + " brought what the pairing's key does not open"); return; } heard(url, *p); });
            w->open(url); } }
    void say(string to, const Bytes& text) { string e = event(topic(k, to, now() / 86400), seal(key(k, to), text, to)); for (auto& w : all) if (w->isOpen()) w->send(e); } };

static rtc::Configuration ice() { rtc::Configuration c; c.disableAutoNegotiation = true; if (env("STUN").size()) c.iceServers.emplace_back("stun:" + env("STUN")); return c; }
static void whenGathered(shared_ptr<rtc::PeerConnection> p, function<void(vector<string>)> f) { weak_ptr<rtc::PeerConnection> w = p; auto once = make_shared<once_flag>(); p->onGatheringStateChange([=](auto s) { if (s != rtc::PeerConnection::GatheringState::Complete) return; auto p = w.lock(); if (p) call_once(*once, [&] { vector<string> c; stringstream d(string(*p->localDescription())); string l; while (getline(d, l)) if (l.rfind("a=candidate:", 0) == 0) { while (l.size() && l.back() == '\r') l.pop_back(); c.push_back(l); } f(c); }); }); }

int main(int c, char** v) { rtc::InitLogger(rtc::LogLevel::Error); string mode = v[1];
    if (mode == "test") { Schnorr s; // BIP-340's test vectors 0 and 1
        auto a = s.sign(unhex(string(63, '0') + "3"), Bytes(32, 0), Bytes(32, 0)); auto b = s.sign(unhex("b7e151628aed2a6abf7158809cf4f3c762e7160f38b4da56a784d9045190cfef"), unhex("243f6a8885a308d313198a2e03707344a4093822299f31d0082efa98ec4e6c89"), unhex(string(63, '0') + "1"));
        bool ok = hex(a.first) == "f9308a019258c31049344f85f89d5229b531c845836f99b08601f113bce036f9" && hex(a.second) == "e907831f80848d1069a5371b402410364bdf1c5f8307b0084c55f1ce2dca821525f66a4a85ea8b71e482a74f382d2ce5ebeee8fdb2172f477df4900d310536c0" && hex(b.second) == "6896bd60eeae296db48a229ff71dfe071bde413e6d43f917dc8dcf8c78de33418906d11ac976abccb20b091292bff4ea897efcb639ea871cfa95f6de339e4b0a";
        Bytes k = randomBytes(32), x = seal(k, "hello", "pc"); bool gcm = unseal(k, x, "pc") == "hello" && !unseal(k, x, "phone") && !unseal(randomBytes(32), x, "pc"); x[14] ^= 1; gcm = gcm && !unseal(k, x, "pc");
        cout << "BIP-340 " << (ok ? "ok" : "WRONG") << ", sealing " << (gcm ? "ok" : "WRONG") << endl; return ok && gcm ? 0 : 1; }
    Relays r; mutex m; if (mode == "pc") { string cert = slurp(v[2]), pem = slurp(v[3]); r.k = v[4]; r.me = "pc"; map<string, shared_ptr<rtc::PeerConnection>> peers; vector<shared_ptr<rtc::DataChannel>> chans; string k = r.k;
        r.heard = [&](string relay, Bytes b) { auto s = read(b); if (!s) return; lock_guard l(m); long age = now() - s->time; if (abs(age) > FRESH) { log(relay + " brought one " + to_string(age) + " s old: refused"); return; } if (peers.count(s->u)) { log(relay + " brought it again: ignored"); return; } log(relay + " brought a phone's offer first");
            auto f = ice(); f.certificatePemFile = cert; f.keyPemFile = pem; f.disableFingerprintVerification = true; auto p = make_shared<rtc::PeerConnection>(f); peers[s->u] = p;
            // Reading the PEM leaves an error on this thread, a relay's, whose next TLS read takes it for its own and closes
            ERR_clear_error(); weak_ptr<rtc::PeerConnection> w = p; string u = s->u;
            p->onDataChannel([&, w](auto d) { chans.push_back(d); auto nonce = make_shared<string>(letters(32)); weak_ptr<rtc::DataChannel> wd = d; d->onMessage([=](auto x) { auto p = w.lock(); auto d = wd.lock(); if (!p || !d) return; bool ok = get<string>(x) == proof(k, *nonce, upper(p->remoteFingerprint().value), upper(p->localDescription()->fingerprint()->value)); log(string("proof ") + (ok ? "good" : "BAD")); d->send(ok ? string("welcome") : string("not-paired")); }); d->send("nonce " + *nonce); });
            whenGathered(p, [&, u](auto cands) { log("answers with " + to_string(cands.size()) + " addresses"); r.say("phone", plain(u, cands)); });
            string z = "00"; for (int i = 1; i < 32; i++) z += ":00"; p->setRemoteDescription(rtc::Description(sdp(u, phonePwd(k, u), z, "active", s->cands), "offer")); p->setLocalDescription(rtc::Description::Type::Answer, {"pc" + u, pcPwd(k, u)}); };
        r.open({v + 6, v + c}, [](auto&) {}); this_thread::sleep_for(chrono::seconds(stoi(v[5]))); _Exit(0); }
    string fp = v[2], k = v[3], u = letters(24); r.k = k; r.me = "phone"; auto p = make_shared<rtc::PeerConnection>(ice()); condition_variable cv; string done, offer; bool answered = false; auto d = p->createDataChannel("mudlet");
    d->onMessage([&](auto x) { string s = get<string>(x); if (s.rfind("nonce ", 0) == 0) d->send(proof(k, s.substr(6), upper(p->localDescription()->fingerprint()->value), upper(fp))); else { lock_guard l(m); done = s; cv.notify_all(); } });
    p->onStateChange([&](auto s) { if (s == rtc::PeerConnection::State::Failed) { lock_guard l(m); done = "failed"; cv.notify_all(); } });
    r.heard = [&](string relay, Bytes b) { auto s = read(b); if (!s || s->u != u) return; lock_guard l(m); log(relay + (answered ? " brought the answer again" : " brought the answer first")); if (answered) return; answered = true; p->setRemoteDescription(rtc::Description(sdp("pc" + u, pcPwd(k, u), fp, "passive", s->cands), "answer")); };
    whenGathered(p, [&](auto cands) { lock_guard l(m); offer = event(topic(k, "pc", now() / 86400), seal(key(k, "pc"), plain(u, cands), "pc")); log("offers " + to_string(cands.size()) + " addresses"); cv.notify_all(); });
    p->setLocalDescription(rtc::Description::Type::Offer, {u, phonePwd(k, u)}); { unique_lock l(m); cv.wait_for(l, chrono::seconds(5), [&] { return offer.size() > 0; }); }
    r.open({v + 4, v + c}, [&](auto& w) { w.send(offer); }); unique_lock l(m); bool in = cv.wait_for(l, chrono::seconds(20), [&] { return done.size() > 0; }); log("phone: " + (in ? done : string("nothing within 20 s"))); l.unlock(); this_thread::sleep_for(chrono::seconds(2)); _Exit(in && done == "welcome" ? 0 : 1); }
