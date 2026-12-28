# Roadmap

What comes next, in which order, and what has to be found out first. It was written on 28 December 2026 after reading the whole code of
[chiaki-ng-swift](https://github.com/chiaki-ng/chiaki-ng-swift) (commit `646fb97e`) and its core (commit `cc0652a6`). Nothing was copied from there. Both have
the same licence as ConsoleShift, so parts can be taken over later if [THIRD_PARTY.md](../THIRD_PARTY.md) says so.

Sizes: **S** is up to a day, **M** a few days, **L** a week or more. **PS5** means that it cannot be finished without trying it on a real one.

## 0.21.0 Speed and delay: written, waits for a real Mac and a real PS5

It was built and tested on GitHub's virtual Macs with Apple silicon. There the picture and the sound go the new way, the colours are the same as macOS
makes them, and a frame is drawn 20 to 30 ms after its place in the stream instead of 150. How smooth it is they cannot tell: the usual way stutters
there too. So before a release: `make test` on a real Mac, an evening with a real PS5, headphones and speakers, an HDR screen.

| | State |
|---|---|
| Ultra Low Latency, a delay of 0 to 0.05 seconds that follows the network | Done |
| Decoding and showing without waiting, no queue in front of the screen | Done for ordinary pictures. HDR is still shown by macOS |
| Sound without the 0.1 seconds that macOS keeps | Done |
| Keyboard, mouse and controller | The mouse moves the stick 250 times a second instead of 125, and the threads for picture and input go before other work |
| Frames, round trip, jitter, lost packets, decoding and drawing | Done, live in the details and in the connection report |
| Comparison with chiaki-ng | The script and the [way to do it](benchmarks.md) are there. The numbers need your Mac and PS5 |

Still open: a lost packet holds the next frames up for 16 ms even if the library could restore the frame at once. chiaki-ng-swift does not wait then
(`video_reorder_queue.cpp`). It is a change in the library, so it comes after the first measurements. **M, PS5**

## 0.22.0 Network and PSN

| | How | |
|---|---|---|
| Reconnect after the Mac slept | Close the session before sleep, wait 3 seconds after waking, take the same way as before. ConsoleShift does nothing about sleep today | M, PS5 |
| Reconnect after another Wi-Fi | Watch the network, do not count tries while there is none, 2 seconds between tries. A break within 15 seconds of network trouble is no goodbye: through PSN we take every one for rest mode today | M, PS5 |
| Choose Local, Home Address or PSN by itself | Only after Connect: Local if the PS5 answers, then the home address, then PSN. The user's own choice stays first | M |
| Quality for home and for the internet, a limit for the bitrate | Two sets of the same settings. The PS5 decides below the limit itself | S |
| Check before connecting | The way to the router, the kind of NAT from two STUN servers, a home address that belongs to the provider (CGNAT). chiaki-ng-swift has the NAT part, CGNAT it has not | M |
| Typing over PSN | chiaki-ng-swift does not solve this either, it leaves the keyboard off. An idea of ours: ask for it only after the first frame | S to try, PS5 |
| A bug to mend before that | Through PSN a message to the PS5 of more than 247 bytes would write past its place in memory (`ctrl_message_send` in `ctrl.c`). The app sends none that long today, typing would | S |
| Mobile internet, kinds of NAT, home address and waking from outside | Tests with a real connection. A checklist comes with this version | PS5 |

## 0.23.0 Picture

| | How | |
|---|---|---|
| Brightness, contrast, saturation, gamma, how sharp | One more step where Ultra Low and Sharper Picture draw anyway | M |
| HDR and tone mapping | First the drawing of HDR has to leave macOS, which needs a real HDR screen to compare | L |
| MetalFX against our filter | Measured before: 0.939 against 0.974 for our filter, see [architecture](architecture.md). It could be an option, but not the better one | S |
| Up to 120 pictures a second | Made-up pictures between the real ones, with Apple's own part for it. It costs at least one frame of delay, so never with Ultra Low | L |
| ProMotion | Ultra Low shows a frame at the next turn of the screen already. To measure: 60 fps on 120 Hz | S |
| Saving battery | 720p or 1080p, no sharpening, HDR off, by itself on battery if the user wants it. chiaki-ng-swift has nothing like it | S |
| Zoom and Stretch | **To decide.** Filling the screen was taken out in 0.20.0, because it cut off the health bars of games | S |

1440p, 4K and 120 fps can only be made on the Mac. The PS5 does not send them: checked on a real one.

## 0.24.0 Controls

| | How | |
|---|---|---|
| Dead zones of both sticks | One number for each, 0.12 at first in chiaki-ng-swift | S |
| Strength of vibration and triggers | The strength exists in the code already, it needs a setting | S |
| Better vibration without a cable | The best find of the study: chiaki-ng-swift turns the PS5's signal into short taps and long hums for Core Haptics, not only into loudness | M |
| Buttons of the controller can be changed, profiles | The same files as for keys | M |
| DualSense Edge | Its paddles have names in GameController | S, needs one |
| Touchpad of the controller on the trackpad | Two halves as in chiaki-ng-swift. Gestures it has not | M |
| A curve for the mouse, smoothing | Not in chiaki-ng-swift. `make test ONLY=mouse` can compare curves | M |
| Which game is running | The protocol does not say it as far as we know. To look at with a real PS5 | S, PS5 |
| Checking all ready-made keys | Only by playing. 55 of them come from lists | Players |
| Sharing profiles | Files exist since 0.10. A public collection is a matter of a folder in this repository | S |

## 0.25.0 Recording and streaming

A longer replay on the disk (10 minutes are about 1 GB at 12 Mbit/s), the microphone as a second track, a folder of your choice, a gallery with trimming, and
how clear the mini window is: **M** each, and nothing stands in the way. For OBS the window can be captured today, a virtual camera is **L** and needs a
paid Apple developer account. Streaming to YouTube and Twitch is **L**: it encodes the picture again and sends it to somebody else's server, so
[privacy](privacy.md) has to change with it.

## 0.26.0 Safety and releases

The order matters: Developer ID and notarization first, because the Keychain ties its entries to the signature. Then keys and PSN tokens move into
the Keychain, then a workflow for releases, then languages.

| | |
|---|---|
| Developer ID, signing, notarization | **Yours to do:** an Apple Developer account, 99 dollars a year. The scripts are **S** after that |
| Keychain | One key there, the accounts stay in the file, encrypted with it. **M** |
| Updates with Sparkle, stable and beta | **To decide.** ConsoleShift promises to make no request the user did not ask for. It could be off at first and ask once. **M** |
| GitHub Actions | Building and testing is there since 0.21.0. Publishing needs the certificate |
| Languages | About all texts are in the code in English. **L**, and somebody has to read every language |
| Website | **M** |

## 1.0.0 More devices

| | |
|---|---|
| Several consoles | Accounts know their console already. **S** |
| PS4 and PS4 Pro | The library can do it, chiaki-ng-swift does it. **M**, needs a PS4 |
| macOS 15 | First to find out what in the app needs macOS 26. **M**, needs a Mac with 15 to test |
| iCloud | Settings and keys for games only, never accounts. Needs the developer account. **M** |
| iPad, iPhone, Apple TV | The interface is AppKit, so it would be a new app around the same library, player and input. **L** each |
| Playing with somebody on two Macs | The PS5 takes one Remote Play at a time. To look at |

## What needs your decision

1. **Zoom and Stretch** in 0.23.0, although filling the screen was taken out in 0.20.0.
2. **Updates by themselves** in 0.26.0, although the app promises not to look for them.
3. **Apple Developer account.** Without it there is no notarization, no iCloud, no virtual camera and no app for iPhone.
