# Proposed: a phone reaching a PC directly, or introduced over public relays

**Proposed, not agreed and not built.** The maintainer of this app has decided that the fallback may use public services;
the other two repositories have not been asked. It changes what desktop Mudlet (Mudlet/Mudlet#13425) and Mudlet for Android
(Mudlet/android#367) do, so each needs the same change. The Mudlet project runs no introducing server, so this has the
phone connect to the PC's address directly, and only where that fails has public servers run by others introduce the
two. The game's text never goes through them. The messages on the channel stay as they are (`architecture.md`, "Playing
through Mudlet on a PC"); the pairing link, the way in and the proof change.

## What it reaches

| Where the PC is | Works |
|---|---|
| On the phone's own Wi-Fi | yes, if the network lets its devices reach each other and the PC's firewall lets the port in |
| A VPS or server | yes, with the UDP port open |
| At home, the phone elsewhere, the port let in (forwarded, or over IPv6) | yes |
| At home, the phone elsewhere, the port not let in | with the fallback, where the routers allow it ("What still does not connect"); how often has not been measured |
| The PC's port not let in, and either end behind a NAT that gives each destination another port, as some mobile networks and offices have | often not; then the player's own VPN, such as Tailscale, whose address goes in the link |
| A network that lets no UDP out | no |

## The link

As now, a base64url JSON payload, with these keys. There is no server, so no page to open: the QR code is for Mudlet's
own scanner, and its address part has yet to be chosen.

| Key | Meaning |
|---|---|
| `v` | 2 |
| `a` | the PC's addresses, each `host:port`, an IPv6 one in brackets: its own on each network, the one the internet sees, and any the player adds (a dynamic DNS name, a VPN's) |
| `fp` | the SHA-256 fingerprint of the PC's certificate, as now |
| `k` | the pairing's secret, 32 random bytes, base64url, as now |
| `r` | the relays the PC listens on for the fallback, `wss:` addresses; left out while it is off |

The PC finds the address the internet sees with a STUN server, as #13425 does, or from the router. The phone asks none
until it falls back.

After the phone's `hello`, and when they change, the PC sends `{"t":"addresses","a":[...],"r":[...]}`, which the phone
keeps in place of the link's: so the relays can change with no update of the app. After a change of address while the
phone is away, only the fallback, the PC's own network, a name among the addresses or a new link reaches it.

## Connecting

`mac(x)` is the HMAC-SHA256 of `x` under `k`, in lowercase hex; `\n` is a line feed.

1. The phone picks a random ICE name `U`, 24 of `a`-`z`, `A`-`Z` and `0`-`9`, new for each attempt and each way in. Its ICE password is the first
   32 digits of `mac("mudlet-ice-phone\n" + U)`; the PC's name is `"pc" + U`, and its password the first 32 of
   `mac("mudlet-ice-pc\n" + U)`. So the phone writes the PC's answer itself, from the link, and sends the first packet.
2. The PC learns `U` from that packet, though it has not heard of the phone (libdatachannel's `IceUdpMuxListener`), and
   works out the same passwords. Without the secret, no path is agreed and the encryption never starts.
   **Anyone can send this packet.** Before anything else the PC drops one whose `U` is not 16 to 64 letters and digits,
   whose two names are not `"pc" + U` and `U`, or whose `U` it has had before, by either way in. It puts no unchecked
   `U` in a session description, and takes an exception from libdatachannel here for a refusal: one packet with a `!` in
   its `U` ended the prototype. This check comes with the first code that listens, and with a test that sends that packet.
3. DTLS, the phone as its client. The phone takes only a certificate whose fingerprint is `fp`. The PC takes any, as it
   cannot know the phone's yet: step 4 does that check.
4. The PC speaks first on the channel: `{"t":"challenge","nonce":"<32 random bytes, base64url>"}`, new for each channel.
   The phone answers `{"t":"proof","mac":"..."}`, `mac("mudlet-remote-2\n" + nonce + "\n" + phone + "\n" + pc)`, where
   `phone` and `pc` are the fingerprints, in uppercase, of the certificates this DTLS connection really used.
5. Only then does the PC take a `hello`, and only then does this phone take the place of one already playing.

What the proof covers: the nonce, so nothing recorded can be used again (desktop's open question 2); both certificates,
so it cannot be passed on to another connection; and the version of this scheme. With no server's page reading the
secret, desktop's open question 3 goes too.

## The fallback

Where no path is found within 8 s, the phone has the two introduced over [Nostr](https://github.com/nostr-protocol/nips/blob/master/01.md)
relays: public WebSocket servers that hand a signed JSON event to whoever has asked for its tag. Two events pass, the
phone's addresses and the PC's. Both ends then send to each other at once, which opens most home routers, and steps 3 to
5 above follow unchanged, the proof with them.

1. While phones may play and the fallback is on, the PC keeps a WebSocket open to each of its three relays, asks for
   events of kind 25050 tagged with the topics below, and opens again one that ends. Kind 25050 is ephemeral, not
   meant to be stored, and others use it for WebRTC too. At each UTC midnight, and on waking from sleep, it asks again
   with the new three days, or a PC left on would hear nothing from the second midnight.
2. The phone picks `U` as in step 1 of "Connecting", asks a STUN server for the address the internet sees, and sends an
   event to every relay of `r`. Whichever brings it to the PC first is enough.
3. The PC does the same with its own addresses and answers. Neither certificate nor password is sent: the phone has
   `fp`, and both work the passwords out from `U`.

| | |
|---|---|
| Topic, the event's `x` tag | `mac("mudlet-topic\n" + to + "\n" + day)`; `to` is `pc` or `phone`, `day` the days since 1970 in UTC. The PC asks for yesterday's, today's and tomorrow's |
| Key | the 32 bytes of the HMAC-SHA256 of `"mudlet-seal\n" + to` under `k` |
| Content | base64 of a random 12-byte nonce, the text under AES-256-GCM with `to` as its additional data, and the 16-byte tag |
| The text | the time in seconds, `U`, and an `a=candidate:` line for each address, a line each, padded with spaces to a multiple of 1024 bytes, at most 4096 |
| The event's own key and signature | a new random key for each event, signed as Nostr asks (BIP-340). They prove nothing here |

### A relay is taken for hostile

- It cannot read or change what passes, nor make an offer of its own: anything the key does not open is dropped. Nor
  can it put itself between the two: that would take the PC's certificate and the proof.
- An event whose sealed time is more than 120 s off, or whose `U` was already had, is dropped, so a replay does nothing.
  A `U` is remembered until 120 s after its own time, and a PC just started takes none from before it started. The phone
  takes one answer, for the `U` it is asking with.
- It cannot set the clock. Relays refuse an event about a minute old, so each gets an event of its own whose
  `created_at`, which only the relay checks, follows the `Date` of that relay's handshake. The sealed time and the
  topic's day are the device's own clock or, where two relays agree with each other and not with it, theirs.
- Anyone can read a topic off a relay and post to it. So what does not open is dropped, and not held against the relay.
  Only one that brings over 1 MB a minute is closed, and opened again after 1 minute, then 2, up to 10, never all at once.
- A phone that came this way has shown that it holds the secret, as its offer opened: it has 2 places of its own, apart
  from the 8 below, and 20 s from the PC's answer to find a path.
- It can refuse or lose events, which the other relays are there for.

**What an operator still learns:** the internet address of the PC, for as long as it listens, and of the phone at each
fallback; that the two belong together; and when. Not that it is Mudlet, unless its traffic gives it away, nor the game,
the player or the text. The changing topics hide a pairing from someone who sees single events, not from a relay the PC
stays connected to, which can follow it from day to day even as its address changes. Anyone who asks a relay for this
kind of event sees the topics, sizes and times, but no address. The STUN server learns each address.

### Which service

Read on 2026-12-22 from each one's own pages, but for what is said to be quoted. "Tried" is from one machine, whose proxy
may have refused some.

| | Allowed | Limits | The PC idle | Needs | Tried |
|---|---|---|---|---|---|
| **Nostr relays** | general-purpose by design. Most publish no terms, nos.lol's page of them was empty; damus.io's operator is quoted, in a copy of a post, as "free for use by everyone (with reasonable spam limits)" | each relay's own, as JSON ([NIP-11](https://github.com/nostr-protocol/nips/blob/master/11.md)): messages of 128 KB or more, 20 or more subscriptions. Rates are not published; damus.io's was said to be 6 posts a minute, in another | a subscription stays open; the common server pings each 55 s | a WebSocket, and a signature none of Qt, CryptoKit or Android has: about 40 lines over OpenSSL | works |
| **WebTorrent trackers** | "free for anyone to use", for torrents: this would be none | none published | announces again every few minutes | a WebSocket alone | two of three opened |
| **ntfy.sh** | its [terms](https://ntfy.sh/docs/terms/) allow it, short of a heavy load | 4096 bytes, 250 messages a day for each address | a request stays open | HTTPS alone: the simplest | no |
| **Public MQTT brokers** | for tests: HiveMQ's "is not intended for private or production data", Mosquitto's is "free to use [...] for any application" but not to be relied on "for anything of importance", EMQX's to "prototype, learn, and test" | not published | yes | an MQTT client | none opened from here |

**Nostr relays, three at once, no two of one operator.** They alone are many, independent, and meant for any
application's messages, and most refusals say why. ntfy.sh is simpler, but one company: when it is down or
changes its mind, so is every player. The trackers are a good second should relays start to refuse this, as they pass
WebRTC offers by design, but only two answered.

First list, all without fee or sign-in: `relay.damus.io`, `nos.lol`, `relay.primal.net`, `offchain.pub`, `nostr.mom`.
`nos.lol` and `nostr.mom` name the same operator, so a PC takes at most one of them. `nostr.oxtr.dev` answered
"blocked", so it is not among them. Each PC picks three at random, to spread the load, and puts another beside one that
refuses; it goes on trying the old one, and both stay in `r`, until its phones have had the new list. The player can put
others in its settings, their own among them. **No operator has been asked.** With many players it would be right to ask, and any may refuse.

### STUN

Both ends ask one in the fallback. Cloudflare says `stun.cloudflare.com` is
[free and unlimited](https://developers.cloudflare.com/realtime/turn/faq/). Desktop and Android use Google's, for which
no terms were found: Cloudflare's first, Google's as the spare. libdatachannel asks one of a list,
picked at random, so the order is the app's to keep, by giving it one at a time.

### What still does not connect

The fallback is no relay for the game. With no TURN server, two ends do not reach each other where one's NAT gives
each destination another port and the other's lets in only the address and port it has sent to, or does the same
itself; nor does any end on a network that lets no UDP out. How many players that is has not been
measured. TURN needs an account and is paid for by what passes, Cloudflare's too past its free part, and no public one
whose terms allow this was found, so there is none here. IPv6 at both ends, or a VPN, still works.

### Turning it off

On the PC, beside "Let a paired phone play through this Mudlet": **Let phones find this PC through public servers**, with
what they learn under it. Off, the PC connects to no relay, its links have no `r`, and it tells phones so in `addresses`.
Turned on later, it reaches a phone only once that phone has connected directly, or has the new link.

## What is lost: playing in a browser

The introducing server that #13425 pairs with also serves the page the QR code opens, on which a phone plays in its
browser with no app. With no server there is no page, so **under this proposal a phone needs the app**.

Whether a static page could take its place, from the specifications and not tried:

- **Over the relays, it looks possible.** A page can open a WebSocket to a relay, and WebCrypto has the HMAC and
  AES-GCM; Nostr's signature needs a small library of its own. A browser chooses its own ICE name and password, so its
  sealed event would have to carry them, and the PC to use those in place of ones worked out from `U`.
- **Directly, not as written here.** The page would have to set the ICE name and password in its own description, which
  the standard forbids and Chrome is
  [ending](https://groups.google.com/g/discuss-webrtc/c/PIJZN5MTZF4). libp2p's
  [WebRTC Direct](https://github.com/libp2p/specs/blob/master/webrtc/webrtc-direct.md) gets round it in its second
  version: the browser keeps its own, and puts its password in the *PC's* name, which the PC reads from the first packet.
  The same would do here, with the PC's password still from `k`, and is worth settling before anything is built, as it
  changes step 1.
- **Someone still has to serve it.** The page reads the secret, so whoever serves it, or changes it, can play as the
  player: desktop's open question 3 comes back. A static page on the project's own site is no service that passes
  players' traffic, but is a thing it hosts and answers for.

## Limits on the PC

Its port answers the internet, so until step 4 is passed a connection is worth nothing:

- At most 8 connections that have not proved themselves, and 2 from one address; packets for more are dropped.
- One that came directly and has no path after 5 s, or no proof 5 s after its channel opened, is closed and its place freed.
- Before the proof, any message but `proof`, or one over 1 KB, closes it.

A stranger who knows the port can still fill the 8 places and keep the phone out while they go on, though not get in:
libdatachannel makes a connection before it checks the packet's password. Checking the password first would close that,
and needs a change to libdatachannel, whose listener does not hand over the packet.

## When it fails

| What happened | The phone sees | It says |
|---|---|---|
| No path directly | nothing for 8 s | that it now looks for the PC through public servers; nothing more if there are none |
| No direct path, and the fallback is off | no `r` | the PC did not answer at any known address: check that Mudlet runs there and its port is let in, or turn on finding it through public servers there, then pair again with its new link |
| No relay opened | every WebSocket failed | the public servers could not be reached: check this device's internet connection |
| The relays refuse | a refused connection, or `OK` with `false`, from each, mostly with why | that they refused, with their reason in the log. For a clock still too far off, to set this device's |
| No answer over the relays | nothing for 10 s after one took the offer | Mudlet on the PC is not answering: check that it runs there; if it does, its phones may have been forgotten or its public servers changed: pair again with its link |
| An answer, but no path | ICE fails, or nothing for 15 s after it | the two found each other, but one of the networks lets no direct connection through: the same Wi-Fi, a port let in, or a VPN |
| Another PC's certificate | DTLS fails, or closes | the answer was not from the paired PC, and was not trusted |
| Proof refused | `{"t":"error","reason":"not-paired"}`, then the end | pair again |
| Too slow to prove | the same with `too-slow` | tries again by itself |
| Another version | the `hello`'s `error`, as now | update both |

Directly, a PC that does not answer says nothing, so its being off, a shut port, a changed address and forgotten phones
look alike. The PC says in its own window when a stranger tried, by address. After a failure the phone waits as now, but
at least 30 s between offers over the relays, so as not to be taken for spam.

## What was tried

A prototype (branch `remote/direct-prototype`, `prototypes/remote-direct`) on libdatachannel 0.25.0, both ends on one Linux
machine:

- The PC took a phone it had never seen, about 0.6 s from start to proof.
- A wrong secret found no path: the PC's connection never got to its encryption. A right path with a wrong proof was
  refused. An earlier version refused another PC's certificate.
- With 8 strangers holding the places and no time limit, a paired phone was kept out, hence the 5 s.
- One packet naming a `U` with a `!` in it ended the PC's process, hence the check in step 2, which is not tried.

The fallback, `prototypes/remote-fallback` on the same branch, each end a process of its own on that machine, through the
real relays with a few encrypted messages:

- A phone on three relays and a PC on two of them, sharing only the secret, were introduced in about 1 s, from start to
  proof. With one of the phone's two relays at an address that does not exist, the other did it. relay.damus.io turned away 5 of the 9
  connections logged with a 503, unless that was the proxy the machine is behind; the others were always there.
- A PC that had sent nothing for 15 minutes, with a ping each 30 s, still had all four relays, and a phone was in after
  0.8 s. Longer was not tried.
- Another secret: the PC heard nothing, and the phone gave up.
- A phone's clock 90 s slow: the relays refused its event, "invalid: ephemeral event expired", where the PC would have
  taken it.
- An event that comes from several relays is taken once.
- The signature gives BIP-340's test vectors 0 and 1.
- libdatachannel leaves an error on OpenSSL's queue as it reads a certificate's PEM, which made the next read on that
  thread close a relay's connection: the PC clears it (`ERR_clear_error`), as Android's fake PC does.

Not tried: an iPhone, Android, Windows, **any router, mobile network or IPv6, or STUN** (no UDP leaves the machine used), so
whether two real networks are joined is not shown; ntfy.sh or a tracker in place of the relays; many players at once;
the time limits, the flood limit, a midnight, taking the time from the relays, or a change of address.

## Left to decide

- Whether the fallback is on from the start. Proposed: on, and said beside the setting, as most home players need it.
- Whether the operators are asked first.
- Whether desktop opens the port with UPnP or NAT-PMP, which needs a library.
- What the QR code's address part is.
- Whether playing in a browser with no app is given up, or a static page does it over the relays. If it may come back, the
  ICE names are to be chosen as in libp2p's second version from the start.
