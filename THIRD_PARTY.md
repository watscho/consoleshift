# Third-party code, tools and services

Everything in ConsoleShift that we did not write: where it comes from, which version, under which licence, what we changed and how to check it.
The app itself carries this page and all licence texts in `ConsoleShift.app/Contents/Resources/licenses`.

## In short

| What | Version | Licence | What it does here | Changed? |
|---|---|---|---|---|
| [chiaki-ng](https://github.com/streetpea/chiaki-ng), library part | v1.10.1 | AGPL-3.0 with OpenSSL exception | The whole Remote Play protocol | [Five changes](#our-changes-to-chiaki-ng) |
| [nanopb](https://github.com/nanopb/nanopb) | 0.4.9.2 | zlib | Reads and writes the protocol's messages | No |
| [Jerasure](https://github.com/streetpea/jerasure) | 2.0 | BSD 3-Clause | Restores lost network packets | No |
| [GF-Complete](https://github.com/streetpea/gf-complete) | 1.0 | BSD 3-Clause | Arithmetic for Jerasure | No |
| [OpenSSL](https://www.openssl.org) | 3, from Homebrew | Apache-2.0 | Encryption of the connection | No |
| [Opus](https://opus-codec.org) | 1, from Homebrew | BSD 3-Clause | Decodes the sound, packs the voice | No |

The first four are in this repository, in `third_party/`. OpenSSL and Opus are installed by `make setup` and built into the app, so their
version is the one Homebrew had on the day of the build. Version 0.11.0 was tested with OpenSSL 3.6.3 and Opus 1.6.1.

Everything else the app uses is part of macOS: AppKit, AVFoundation, GameController, CoreHaptics, WebKit and other Apple frameworks. The icons
on the buttons are Apple's SF Symbols, which macOS draws. They are not in this repository.

## Code in this repository

| Folder | Exact origin | What we took | Licence text |
|---|---|---|---|
| `third_party/chiaki-ng` | [`streetpea/chiaki-ng@f30da0aa`](https://github.com/streetpea/chiaki-ng/tree/f30da0aaeb96fc0026cc03683153f682352e7d7c) | `lib`, `LICENSES`, `COPYING` | `COPYING`, `LICENSES/AGPL-3.0-only-OpenSSL.txt` |
| `third_party/nanopb` | [`nanopb/nanopb@160d4f09`](https://github.com/nanopb/nanopb/tree/160d4f09e5fabb2b66aa2dea32d4f38ace2c4b3f) | The C runtime, without the generator | `LICENSE.txt` |
| `third_party/jerasure` | [`streetpea/jerasure@505ccb4b`](https://github.com/streetpea/jerasure/tree/505ccb4bc69eee8d7ea40a6089a056b99671134f) | The five C files the library uses, headers | `License.txt`, `COPYING` |
| `third_party/gf-complete` | [`streetpea/gf-complete@fa54a467`](https://github.com/streetpea/gf-complete/tree/fa54a4670a5705c84abf6c24b92b0cd479625478) | The C files the library uses, headers | `License.txt`, `COPYING` |

These are the commits chiaki-ng v1.10.1 itself points to. chiaki-ng continues the original Chiaki by Florian Märkl. Without their work and the
work of all Chiaki contributors this app would not exist.

**Check it yourself.** This compares every file with the originals on GitHub by checksum and reports anything that differs:

```bash
make verify
```

### Our changes to chiaki-ng

Nine files differ. The exact differences are in `third_party/patches/`.

1. `lib/src/takion.c`, since 2026-12-25. The socket's receive buffer is 4 MB instead of 100 KB. With a heavy stream, packets were lost on the Mac
   itself because the old buffer overflowed:
   [`0001-larger-udp-receive-buffer.patch`](third_party/patches/0001-larger-udp-receive-buffer.patch).
2. `lib/src/ctrl.c` and `lib/include/chiaki/ctrl.h`, since 2026-12-26. They matter when the PS5 opens its keyboard. A message with an unexpected
   length used to end the whole app and is now reported in the log, and a text longer than about 450 bytes used to end the session:
   [`0002-keyboard-text-of-any-length.patch`](third_party/patches/0002-keyboard-text-of-any-length.patch).
3. `lib/src/takion.c` and `lib/src/regist.c`, since 2026-12-26. The sockets for the stream and for linking an account take a port before they
   connect. Without one, a VPN on the Mac that looks at every connection cut them off:
   [`0003-port-before-connecting.patch`](third_party/patches/0003-port-before-connecting.patch).
4. `lib/src/packetstats.c`, since 2026-12-27. The count of lost sound packets was wrong at the start, about every eleven minutes, when their
   16-bit numbers begin again, and after a packet that came twice. The PS5 was told about heavy losses that never happened:
   [`0004-lost-sound-packets-counted-right.patch`](third_party/patches/0004-lost-sound-packets-counted-right.patch).
5. `lib/src/session.c`, since 2026-12-27. It matters when playing through PSN. Whoever pressed Disconnect while the PS5 was still checking who
   connects waited forever: two threads of the library waited for each other:
   [`0005-stop-while-registering.patch`](third_party/patches/0005-stop-while-registering.patch).
6. `lib/src/remote/holepunch.c`, since 2026-12-28. When playing through PSN, the first packet of the PS5 came before the Mac's own. Security software
   on the Mac dropped it and then cut that way off for good. Now the Mac writes to every address of the PS5 first:
   [`0006-first-packet-from-here.patch`](third_party/patches/0006-first-packet-from-here.patch).
7. `lib/src/takionsendbuffer.c` and `lib/include/chiaki/takionsendbuffer.h`, since 2026-12-28. The library measured the way to the PS5 and back only
   while connecting. Now it also notes how long the PS5 takes to confirm a packet, so the app can show it while you play. Nothing more is sent:
   [`0007-round-trip-while-playing.patch`](third_party/patches/0007-round-trip-while-playing.patch).

### Left out of chiaki-ng

Its app and everything it needs. The part of the library that works over the internet, `lib/src/remote/`, is used with change 6, but without the four
libraries it was written for: curl, json-c, libevent and miniupnpc. `src/Online/Web.m`, `Json.m` and `Wait.m` answer its calls with what macOS brings
along. They and the short headers in `src/Online/include` were written for this project and have only the names and types the library uses. The
declarations of curl come with Apple's tools, curl itself is not linked.

Three things of that part are switched off: opening ports in the router by itself, repairing the certificate of a server, which is left to macOS, and
loading a long public list of STUN servers. The app has a short list of its own, see [Services](#services).

### Generated code

`third_party/generated/takion.pb.c` and `.h` are made from `third_party/chiaki-ng/lib/protobuf/takion.proto` by nanopb's generator. To make
them again you need the full nanopb 0.4.9.2 and Python with `grpcio-tools` and `protobuf`:

```bash
python3 -m grpc_tools.protoc -Ithird_party/chiaki-ng/lib/protobuf -otakion.pb third_party/chiaki-ng/lib/protobuf/takion.proto
python3 /path/to/nanopb/generator/nanopb_generator.py takion.pb
```

`third_party/generated/chiaki/config.h` is what chiaki-ng's CMake would write: sound on, its own video decoders off.

## Read, but not copied

- The controller code in `src/Input/Gamepad.m` was written after reading how chiaki-ng's own app (AGPL-3.0) turns controllers and vibration
  into protocol messages.
- [SDL](https://github.com/libsdl-org/SDL) (zlib licence), its macOS controller source, was read to learn how macOS reports the motion sensors
  and the touchpad.
- `src/Input/Cable.m` was written after reading how chiaki-ng's own app plays vibration through the sound device of a DualSense, and what stands where
  in the messages to this controller: `SDL_hidapi_ps5.c` in SDL and
  [`hid-playstation.c`](https://github.com/torvalds/linux/blob/master/drivers/hid/hid-playstation.c) in Linux (GPL-2.0-or-later). The four numbers for
  weaker vibration and triggers are the ones of chiaki-ng.
- `src/Input/Air.m` was written after reading [a change proposed for chiaki-ng](https://github.com/chiaki-ng/chiaki-ng/pull/858) (AGPL-3.0), which found
  out how macOS sends vibration to a DualSense over Bluetooth, and which names [DS5Dongle](https://github.com/awalol/DS5Dongle) as the source of the
  layout of that message. The wrapping of the other messages and the checksum were read in the same two files of SDL and Linux.

- `src/Online/PSN.m` was written after reading how chiaki-ng's own app (AGPL-3.0) signs in to PSN, lists the consoles and starts a session through it.
  The name and password with which an app introduces itself to Sony's sign-in page are the ones of Sony's Remote Play app, as in chiaki-ng. They
  are the same for everybody and open nothing without the user's own sign-in.

## Made for this project

The code in `src/`, `scripts/` and `tests/`, the app icon, the drawn controller in the keyboard settings, the game scene in the README and the
test clips. The icon and the scene are drawn by `scripts/icon.swift` and `scripts/scene.swift`. The clips in `tests/clips` are synthetic patterns
encoded with [FFmpeg](https://ffmpeg.org) and x265. Those two tools are not part of the app. There is no Sony artwork and no game footage.

The code was written with the help of an AI assistant, Claude Code.

## Services

| Service | When | What is sent |
|---|---|---|
| [psntools.com](https://www.psntools.com) | Only after you press **Find by Nickname** | The nickname, as when you open the site in a browser. The app loads the page out of sight and reads the account ID from it |
| Sony: `sony.com`, `playstation.com`, `playstation.net`, `sonyentertainmentnetwork.com` | Only with **Online: PSN**: when you sign in and while connecting | What you type on Sony's sign-in page. After that the key PSN gave out for it, which of your consoles is called, and the addresses of the Mac at which the PS5 can reach it |
| STUN servers: `stun.cloudflare.com`, `stun.l.google.com`, `stun1.l.google.com`, `stun.moonlight-stream.org` | With **Online: PSN** while connecting, and when you press **Find** in **Home Address…** | A question without any data. The answer is the address that the Mac has on the internet |

None of them is ours, and each may change or stop at any time. Without psntools.com the ID can be
[entered by hand](docs/getting-started.md#find-the-account-id-yourself). If you publish your own version of ConsoleShift, agree on the use of the site
with its owners or remove the button. Sony has published nothing about the way through PSN and has not approved this app or chiaki-ng.

## What the licence asks of you

ConsoleShift is under AGPL-3.0 because chiaki-ng is. In short: you may use, change and share it. If you give the app to others, give them the complete
source code of that version under the same licence, and say what you changed. `make package` puts the app and its source into one archive. This
is a summary, the text in [LICENSE](LICENSE) is what counts.
