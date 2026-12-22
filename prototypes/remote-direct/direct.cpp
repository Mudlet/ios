// Prototype of a phone reaching a PC with no introducing server (docs/remote-direct.md), not product code.
// direct pc <port> <cert.pem> <key.pem> <seconds>  |  direct phone <host> <port> <fingerprint> <secret> [<secret for the proof alone>]
#include <rtc/rtc.hpp>
#include <openssl/hmac.h>
#include <iostream>
#include <fstream>
#include <sstream>
#include <chrono>
#include <thread>
#include <future>
#include <random>
using namespace std;
static string mac(string k,string m){unsigned char o[32];unsigned n;HMAC(EVP_sha256(),k.data(),k.size(),(const unsigned char*)m.data(),m.size(),o,&n);string s;char b[3];for(unsigned i=0;i<n;i++){snprintf(b,3,"%02x",o[i]);s+=b;}return s;}
static string rnd(int n){random_device r;string s;const char*a="abcdefghijklmnopqrstuvwxyz0123456789";for(int i=0;i<n;i++)s+=a[r()%36];return s;}
static string slurp(string p){ifstream f(p);stringstream s;s<<f.rdbuf();return s.str();}
static string sdp(string ufrag,string pwd,string fp,string setup,string cand){return "v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\ns=-\r\nt=0 0\r\na=group:BUNDLE 0\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\nc=IN IP4 0.0.0.0\r\na=mid:0\r\na=setup:"+setup+"\r\na=ice-ufrag:"+ufrag+"\r\na=ice-pwd:"+pwd+"\r\na=fingerprint:sha-256 "+fp+"\r\na=sctp-port:5000\r\na=max-message-size:262144\r\n"+cand;}
// ICE's names and passwords, from the name U the phone picks and the pairing's secret: neither is in the link
static string pcName(string u){return "pc"+u;}
static string pcPwd(string k,string u){return mac(k,"mudlet-ice-pc\n"+u).substr(0,32);}
static string phonePwd(string k,string u){return mac(k,"mudlet-ice-phone\n"+u).substr(0,32);}
static string proof(string k,string nonce,string phoneFp,string pcFp){return mac(k,"mudlet-remote-2\n"+nonce+"\n"+phoneFp+"\n"+pcFp);}
static string upper(string s){for(char&c:s)c=toupper(c);return s;}
const size_t MAX_HALF_OPEN=8;
int main(int c,char**v){ rtc::InitLogger(rtc::LogLevel::Error); string mode=v[1];
 if(mode=="pc"){ uint16_t port=stoi(v[2]); string cert=slurp(v[3]),key=slurp(v[4]),secret="s3cret";
  mutex m; map<string,shared_ptr<rtc::PeerConnection>> peers; int full=0; vector<shared_ptr<rtc::DataChannel>> ch;
  rtc::IceUdpMuxListener l(port);
  l.OnUnhandledStunRequest([&](rtc::IceUdpMuxRequest q){ thread([&,q]{ lock_guard g(m); if(q.localUfrag!=pcName(q.remoteUfrag)||q.remoteUfrag.size()<16||peers.count(q.remoteUfrag))return; if(peers.size()>=MAX_HALF_OPEN){if(!full++)cout<<"PC: "<<MAX_HALF_OPEN<<" half-open, no more taken"<<endl;return;}
    cout<<"PC: an unknown phone from "<<q.remoteAddress<<endl;
    rtc::Configuration cf; cf.certificatePemFile=cert; cf.keyPemFile=key; cf.enableIceUdpMux=true; cf.portRangeBegin=cf.portRangeEnd=port; cf.disableAutoNegotiation=true; cf.disableFingerprintVerification=true;
    auto p=make_shared<rtc::PeerConnection>(cf); peers[q.remoteUfrag]=p; weak_ptr<rtc::PeerConnection> w=p;
    p->onDataChannel([&,w,secret](shared_ptr<rtc::DataChannel> d){ ch.push_back(d); auto nonce=make_shared<string>(rnd(32)); weak_ptr<rtc::DataChannel> wd=d;
      d->onMessage([w,wd,nonce,secret](rtc::message_variant x){ auto p=w.lock();auto d=wd.lock(); if(!p||!d)return; string fp=p->remoteFingerprint().value; bool ok=get<string>(x)==proof(secret,*nonce,upper(fp),upper(p->localDescription()->fingerprint()->value)); cout<<"PC: proof "<<(ok?"good":"BAD")<<endl; d->send(ok?string("welcome"):string("not-paired")); });
      d->send("nonce "+*nonce); });
    p->onStateChange([](auto st){cout<<"PC: peer "<<st<<endl;}); string z; for(int i=0;i<32;i++) z+=i?":00":"00";
    p->setRemoteDescription(rtc::Description(sdp(q.remoteUfrag,phonePwd(secret,q.remoteUfrag),z,"active",""),"offer"));
    p->setLocalDescription(rtc::Description::Type::Answer,{pcName(q.remoteUfrag),pcPwd(secret,q.remoteUfrag)}); }).detach(); });
  cout<<"PC: listening"<<endl; this_thread::sleep_for(chrono::seconds(stoi(v[5]))); _Exit(0);
 } else { auto t0=chrono::steady_clock::now(); string u=rnd(24); rtc::Configuration cf; cf.disableAutoNegotiation=true; auto p=make_shared<rtc::PeerConnection>(cf); promise<string> done; 
  auto d=p->createDataChannel("mudlet"); string secret=v[5];
  p->onStateChange([&](auto s){ if(s==rtc::PeerConnection::State::Failed){try{done.set_value("failed");}catch(...){}} });
  d->onMessage([&](rtc::message_variant x){ string s=get<string>(x); if(s.rfind("nonce ",0)==0){ string own=p->localDescription()->fingerprint()->value; d->send(proof(v[6]?v[6]:secret,s.substr(6),upper(own),upper(v[4]))); } else try{done.set_value(s);}catch(...){} });
  p->setLocalDescription(rtc::Description::Type::Offer,{u,phonePwd(secret,u)});
  p->setRemoteDescription(rtc::Description(sdp(pcName(u),pcPwd(secret,u),v[4],"passive",string("a=candidate:1 1 UDP 2122317823 ")+v[2]+" "+v[3]+" typ host\r\na=end-of-candidates\r\n"),"answer"));
  auto f=done.get_future(); string r=f.wait_for(chrono::seconds(12))==future_status::ready?f.get():"timeout";
  cout<<"phone: "<<r<<" after "<<chrono::duration_cast<chrono::milliseconds>(chrono::steady_clock::now()-t0).count()<<" ms"<<endl; _Exit(0);} }
