# Third-party code, tools and services

Everything in ConsoleShift that we did not write: where it comes from, which version, under which licence, what we changed and how to check it.
The app itself carries this page and all licence texts in `ConsoleShift.app/Contents/Resources/licenses`.

## In short

| What | Version | Licence | What it does here | Changed? |
|---|---|---|---|---|
| [chiaki-ng](https://github.com/streetpea/chiaki-ng), library part | v1.10.1 | AGPL-3.0 with OpenSSL exception | The whole Remote Play protocol | [Three changes](#our-changes-to-chiaki-ng) |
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

Five files differ. The exact differences are in `third_party/patches/`.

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

### Left out of chiaki-ng

Its app and everything it needs, and the parts of the library that work over the internet: signing in to PSN, connecting from outside the home,
and the curl library. `src/Support/NoInternet.c` stands in for them and always answers "not available".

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

## Made for this project

The code in `src/`, `scripts/` and `tests/`, the app icon, the drawn controller in the keyboard settings, the game scene in the README and the
test clips. The icon and the scene are drawn by `scripts/icon.swift` and `scripts/scene.swift`. The clips in `tests/clips` are synthetic patterns
encoded with [FFmpeg](https://ffmpeg.org) and x265. Those two tools are not part of the app. There is no Sony artwork and no game footage.

The code was written with the help of an AI assistant, Claude Code.

## Services

| Service | When | What is sent |
|---|---|---|
| [psntools.com](https://www.psntools.com) | Only after you press **Find by Nickname** | The nickname, as when you open the site in a browser. The app loads the page out of sight and reads the account ID from it |

The site is not ours and may change or stop at any time. Then the ID can be
[entered by hand](docs/getting-started.md#find-the-account-id-yourself). If you publish your own version of ConsoleShift, agree on the use of the site
with its owners or remove the button.

## What the licence asks of you

ConsoleShift is under AGPL-3.0 because chiaki-ng is. In short: you may use, change and share it. If you give the app to others, give them the complete
source code of that version under the same licence, and say what you changed. `make package` puts the app and its source into one archive. This
is a summary, the text in [LICENSE](LICENSE) is what counts.
