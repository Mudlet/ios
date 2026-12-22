# Proposed: a phone reaching a PC with nothing in between

**Proposed, not agreed and not built.** It changes what desktop Mudlet (Mudlet/Mudlet#13425) and Mudlet for Android
(Mudlet/android#367) do, so each needs the same change. The Mudlet project runs no introducing server, so this has the
phone connect to the PC's address directly. The messages on the channel stay as they are (`architecture.md`, "Playing
through Mudlet on a PC"); the pairing link, the way in and the proof change.

## What it reaches

| Where the PC is | Works |
|---|---|
| On the phone's own Wi-Fi | yes, if the network lets its devices reach each other and the PC's firewall lets the port in |
| A VPS or server | yes, with the UDP port open |
| At home, the phone on mobile data | only if the port is let in: forwarded, opened by UPnP or NAT-PMP, or over IPv6 let through the router |
| Behind a provider's shared address (carrier NAT), no IPv6 | no: the player's own VPN, such as Tailscale, whose address goes in the link |

## The link

As now, a base64url JSON payload, with these keys. There is no server, so no page to open: the QR code is for Mudlet's
own scanner, and its address part has yet to be chosen.

| Key | Meaning |
|---|---|
| `v` | 2 |
| `a` | the PC's addresses, each `host:port`, an IPv6 one in brackets: its own on each network, the one the internet sees, and any the player adds (a dynamic DNS name, a VPN's) |
| `fp` | the SHA-256 fingerprint of the PC's certificate, as now |
| `k` | the pairing's secret, 32 random bytes, base64url, as now |

The PC finds the address the internet sees with a STUN server, as #13425 does, or from the router. The phone asks none.

After the phone's `hello`, and when they change, the PC sends `{"t":"addresses","a":[...]}`, which the phone keeps in
place of the link's. A change while the phone is away cuts it off until it is on the PC's own network or has a new
link, unless one of the addresses is a name.

## Connecting

`mac(x)` is the HMAC-SHA256 of `x` under `k`, in lowercase hex; `\n` is a line feed.

1. The phone picks a random ICE name `U`, at least 16 letters and digits, new each time. Its ICE password is the first
   32 digits of `mac("mudlet-ice-phone\n" + U)`; the PC's name is `"pc" + U`, and its password the first 32 of
   `mac("mudlet-ice-pc\n" + U)`. So the phone writes the PC's answer itself, from the link, and sends the first packet.
2. The PC learns `U` from that packet, though it has not heard of the phone (libdatachannel's `IceUdpMuxListener`), and
   works out the same passwords. Without the secret, no path is agreed and the encryption never starts.
3. DTLS, the phone as its client. The phone takes only a certificate whose fingerprint is `fp`. The PC takes any, as it
   cannot know the phone's yet: step 4 does that check.
4. The PC speaks first on the channel: `{"t":"challenge","nonce":"<32 random bytes, base64url>"}`, new for each channel.
   The phone answers `{"t":"proof","mac":"..."}`, `mac("mudlet-remote-2\n" + nonce + "\n" + phone + "\n" + pc)`, where
   `phone` and `pc` are the fingerprints, in uppercase, of the certificates this DTLS connection really used.
5. Only then does the PC take a `hello`, and only then does this phone take the place of one already playing.

What the proof covers: the nonce, so nothing recorded can be used again (desktop's open question 2); both certificates,
so it cannot be passed on to another connection; and the version of this scheme. With no server's page reading the
secret, desktop's open question 3 goes too.

## Limits on the PC

Its port answers the internet, so until step 4 is passed a connection is worth nothing:

- At most 8 connections that have not proved themselves, and 2 from one address; packets for more are dropped.
- One with no path after 5 s, or no proof 5 s after its channel opened, is closed and its place freed.
- Before the proof, any message but `proof`, or one over 1 KB, closes it.

A stranger who knows the port can still fill the 8 places and keep the phone out while they go on, though not get in:
libdatachannel makes a connection before it checks the packet's password. Checking the password first would close that,
and needs a change to libdatachannel, whose listener does not hand over the packet.

## When it fails

| What happened | The phone sees | It says |
|---|---|---|
| Mudlet not running, port shut, address changed, or the PC's phones forgotten | no path within 15 s | the PC did not answer at any known address: check that Mudlet runs there and its port is let in; if its phones were forgotten, pair again |
| Another PC's certificate | DTLS fails, or closes | the answer was not from the paired PC, and was not trusted |
| Proof refused | `{"t":"error","reason":"not-paired"}`, then the end | pair again |
| Too slow to prove | the same with `too-slow` | tries again by itself |
| Another version | the `hello`'s `error`, as now | update both |

The first row holds four causes the phone cannot tell apart, as a PC that does not answer says nothing. A forgotten
phone lands there too: its secret fails at step 2. The PC says in its own window when a stranger tried, by address.

## What was tried

A prototype (branch `remote/direct-prototype`, `prototypes/remote-direct`) on libdatachannel 0.25.0, both ends on one Linux
machine:

- The PC took a phone it had never seen, about 0.6 s from start to proof.
- A wrong secret found no path: the PC's connection never got to its encryption. A right path with a wrong proof was
  refused. An earlier version refused another PC's certificate.
- With 8 strangers holding the places and no time limit, a paired phone was kept out, hence the 5 s.

Not tried: an iPhone, Android, Windows, any router, mobile network or IPv6, the 5 s limits, or a change of address.

## Left to decide

- Whether to add a fallback for home players who cannot let a port in, over public services run by others, or leave
  those to a VPN.
- Whether desktop opens the port with UPnP or NAT-PMP, which needs a library.
- What the QR code's address part is.
