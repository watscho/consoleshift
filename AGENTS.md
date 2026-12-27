# ConsoleShift: instructions for AI agents

Native macOS app (Objective-C, AppKit) that shows a PS5 in a window and sends input back, over the home network only. The Remote Play protocol
comes from the bundled C library chiaki-ng. No Xcode project, no package manager, no server.

## Commands

| Task | Command |
|---|---|
| Check the machine | `make setup` |
| Build | `make` → `build/ConsoleShift.app` |
| Build and open | `make run` |
| All tests, about two minutes, no PS5 | `make test` |
| One test | `make test ONLY=recording` (names in `tests/run.sh`) |
| Measure how smooth the picture is, 70 s | `make test ONLY=pace`, not a part of `make test` |
| Check a real DualSense, on a USB cable or on Bluetooth, 20 s, no PS5 | `make test ONLY=dualsense`, not a part of `make test` |
| Format `src/` | `make format` |
| Compare `third_party/` with upstream | `make verify` (needs internet) |
| Redraw `docs/images` | `make screenshots` (needs ffmpeg) |
| Archive with app and source | `make package` |
| Disk image for a release | `make dmg` → `dist/ConsoleShift.dmg` |

Test output and pictures land in `build/test/results/<name>/` and `build/test/results/*.png`. Look at the pictures after changing the interface.

## Where to change what

| To change | Open |
|---|---|
| Launch, main window, quitting | `src/App/App.m` |
| Connecting, reconnecting, library callbacks, refusal texts | `src/App/App+Session.m` |
| Account list screen | `src/App/App+Home.m` |
| Add Account window, ID lookup, linking | `src/App/App+Pairing.m` |
| Status, turning on, rest mode | `src/App/App+Power.m`, `src/Console/Discovery.m` |
| Rest mode on quitting or closing the window | `endPlay:` and `restAndQuit` in `src/App/App+Power.m`, `applicationShouldTerminate:` in `src/App/App.m` |
| Menus of the app | `src/App/App+Menu.m` |
| Icon in the macOS menu bar | `src/App/App+MenuBar.m` |
| Buttons over the picture | `src/App/App+Panel.m` |
| Delay choices, Auto | `src/App/App+Delay.m`, the rule: `autoDelay` in `src/Video/Timing.m` |
| Connection hints | `src/App/App+Hints.m` |
| Connection numbers in the corner, the panel with the details | `src/App/App+Numbers.m` |
| On whose side the trouble is, PS5 or Mac | `src/Console/Router.m`, the rule: `addWay` in `src/Video/Timing.m`, the words: `cure:` in `src/App/App+Hints.m` |
| Connection report, a CSV file | `src/App/App+Report.m` |
| Counters: real delay, gaps between frames, lost packets | `src/Video/Timing.m`, `stats:lost:` in `src/Video/Player.m` |
| Screenshots, recording, the last moment | `src/App/App+Capture.m`, `src/Video/Recorder.m`, the ring in `src/Video/Player.m` |
| Sharing and the lighter copy | `src/App/App+Share.m`, `src/Video/Lighter.m` |
| Smoothness, timing, decoding, sound | `src/Video/Player.m` |
| Fill the Screen, full screen without bars | `cutOff` and `syncPixels` in `src/App/App.m`, `toggleFill:` in `src/App/App+Menu.m` |
| Sharper picture | `src/Video/Sharper.m`, the part `Sharper picture` in `src/Video/Player.m` |
| Resolution, frame rate, bitrate | `src/Console/Quality.m` |
| Speed, Balanced, Quality, Custom | `src/App/App+Presets.m` |
| Controller, vibration, triggers | `src/Input/Gamepad.m`, `src/App/App+Controller.m` |
| DualSense on a USB cable: vibration as sound, messages to the controller | `src/Input/Cable.m`, the signal and its moment: `src/Input/Feel.m`, when it is used: `look:as:` and `wire:` in `src/Input/Gamepad.m` |
| DualSense on Bluetooth: vibration in messages | `src/Input/Air.m`, only while Bluetooth is quick: `heard:` in `src/Input/Gamepad.m` |
| Volume of the controller in macOS | `quieter` in `src/Support/Devices.m`, `tellQuiet` in `src/App/App+Controller.m` |
| Keyboard and mouse | `src/Input/Keys.m`, `src/App/App+Keyboard.m` |
| How mouse movement becomes speed, Quicker mouse | `src/Input/Moves.m` |
| Mouse or trackpad: which one it is, their own speeds, aiming, up and down | `notice:` and `look` in `src/Input/Keys.m` |
| Wheel, scrolling with two fingers | `wheel:` and `roll:` in `src/Input/Keys.m`, the rule: `slide` in `src/Input/Moves.m` |
| Press once to hold | `_stay` in `src/Input/Keys.m` |
| Shortcuts of macOS during a game | `src/Input/Shortcuts.m`, `keysEvent:` in `src/App/App+Keyboard.m` |
| What macOS has set for the trackpad | `src/Input/Trackpad.m` |
| Driving keys in a car | `carSign` and `weigh` in `src/Input/Gamepad.m`, `car:` in `src/App/App+Keyboard.m` |
| Typing on the PS5 | `src/App/App+Typing.m` |
| Microphone, voice chat | `src/Input/Mic.m`, `src/App/App+Mic.m` |
| Talking while a key is held | `talkKey:` in `src/App/App+Mic.m`, `TALK` in `src/Input/Keys.m` |
| Which speakers and which microphone | `src/Support/Devices.m`, `src/App/App+Devices.m`, `playOn:` in `src/Video/Player.m` |
| Ready-made keys for games | `src/Input/Games.m` |
| Key editor | `src/Input/KeysEditor.m` |
| Files with keys (`.consoleshiftkeys`, earlier `.l3r3keys`) | the part `Files` in `src/Input/Keys.m`, the type in `resources/Info.plist` |
| Stored accounts | `src/Console/Accounts.m` |
| Tests | `src/App/App+SelfTest.m`, `tests/run.sh` |

`App` is a single object split into categories. Shared variables and the methods of every category are declared in `src/App/AppInternal.h`. A new
source file under `src/` is picked up by the Makefile by itself. Read `docs/architecture.md` for the data flow and threads before you touch
`Player.m` or `App+Session.m`.

## Rules that must not break

1. **Secrets.** Never log, print, commit or send `regist_key`, `rp_key`, account IDs or tokens. The library's debug log level stays off because it
   prints keys, and `chiakiLog` leaves out what it prints byte by byte. Keys live only in `accounts.plist`, permissions 0600.
2. **Never read, change or copy the user's real accounts and settings**, `~/Library/Application Support/local.ps5-view` and the settings domain
   `local.ps5-view`. Tests go through `tests/isolated.sh`. `CFFIXED_USER_HOME` alone is not enough: it moves files but not settings, which follow
   the bundle id.
3. **Never contact a real PS5 without the user's permission for that run.** It can turn the console on or off, or interrupt a game. This means
   pressing Connect, `--consoletest`, `--find` and `wakePS5`. `make test` never does it.
4. **Keep the bundle id `local.ps5-view`.** It comes from the first name of the app. Changing it loses the accounts and settings of every user.
5. **Home network only.** No PSN sign-in, no telemetry, no update checks. The only internet request is the ID lookup the user starts. Never try to get
   around a site's bot check.
6. **`third_party/` stays as upstream made it.** If a change is unavoidable: smallest possible, dated comment in the code, patch in
   `third_party/patches/`, entry in `THIRD_PARTY.md`, and the file in `EXPECTED` of `scripts/verify-third-party.py`.
7. **New third-party code, art or services** go into `THIRD_PARTY.md` with origin, version and licence. The licence must be compatible with AGPL-3.0.
   No Sony artwork, no game footage.
8. **Rows of `kPic` in `Quality.m` are saved in settings by number.** Add new rows at the end. Action ids in `Keys.m` and game ids in
   `Games.m` are saved too, also in files people send each other: never rename them.
9. **Test code stays inside `#ifdef CONSOLESHIFT_TESTS`** and never gets into the released app.

## Do not try again

Checked on a real PS5, see `docs/architecture.md`: 4K and 1440p (the session ends), 80, 100 and 120 fps (it sends 30), a higher bitrate limit (it
decides itself).

## Things that surprise

- `gSession` is valid only while `gLive` is true. Library callbacks run on the library's threads: hand the data over and return, never block and never
  touch AppKit there.
- `Player` keeps its state on its own queue. Its public methods may be called from any thread.
- `-[App oneSession:]` blocks the `ctl` queue for the whole session. Do not put other work on that queue.
- For about 8 seconds after a session the PS5 answers "in use" to its own previous client. This is not another user.
- The delay changes smoothly only through `setRate:time:atHostTime:` with a moment slightly ahead, see `syncClock:`.
- Sound never plays less than 0.1 s behind. With a shorter delay frames are shown ahead of it, see `early`: `_vpts` is a frame's place in the
  stream, for recordings, and `_due` is when it is shown.
- `audioOutputDeviceUniqueID` of `AVSampleBufferAudioRenderer` never goes back to nil, that is an exception. A renderer that failed stays so, a flush
  does not help. A new one stops the clock for about 0.1 s. See `playOn:` and `newSound`.
- On another device the sound that waits for its turn is thrown away, and only a notification tells about it, see `soundAgain`.
- A frame that builds on a lost one cannot be decoded, and neither can the next ones until a keyframe. `Sharper` notices it and `Player` asks for one.
- A recording can start only with a keyframe. Ask for one with `needKeyframe`.
- `AVAssetReaderVideoCompositionOutput` gives a wrong first frame: black, or HDR without conversion. `Lighter` puts the second one in its place.
- A view inside an open menu must not be replaced or removed: AppKit throws an exception. See `iconTop:`.
- macOS slows down the timers of an app without windows. See `stayAwake`.
- `terminate:` during a session waits inside itself for `finish:`, which comes over the main queue. Called from a block of that queue it waits in vain
  and the app is killed after 4 seconds. Use `soon`.
- macOS draws no frames in a covered window, so tests that count frames keep theirs on top. With the screen locked or off they fail.
- In Low Power Mode macOS shows only every second frame in about half of the launches, so `delay` and `sharp` fail at random. Neither
  `beginActivity` nor the moment between two refreshes of the screen changes that. Why is not known, and a real session was not looked at.
- With a VPN on the Mac that looks at every connection, a UDP packet is lost if its socket is closed at once, see
  `wakePS5`, and a UDP socket that calls `connect` without `bind` first is cut off with "Broken pipe". The `connect` test watches for the second.
- A socket for echo requests also gets the answers to every other program's, so `Router` compares the id and the address.
- Which preset is on is not saved, `presetNow` sees it from the settings. `custom` holds the user's last own ones.
- `delay` is always the delay in use. Only when `auto` is on may the app change it by itself.
- What the user types for the PS5 may be a password. Never log it, only that the PS5 asked.
- `chiaki_session_toggle_microphone` and `_connect_microphone` write to the connection from the calling thread and can mix with its heartbeat. Use
  `chiaki_ctrl_send_message`, see `tellMic`.
- Tests never open the real microphone: `Mic.pretend`. A new build has a new signature, so macOS asks for the microphone again.
- The keys for talking are in no profile and no file, `addTalk` puts them into every layout where they are free. A file from somebody else must not
  open the microphone.
- Names and UIDs of sound devices never go into the log: a name often says whose it is, and a UID can be a Bluetooth address. `kindOfDevice` is for it.
- Every message of macOS to a DualSense (light, triggers, rumble) also switches its handles to plain rumble, and vibration as sound is not felt any
  more. So with `Cable` or `Air` in use nothing goes through GameController or CoreHaptics. Seen on a real one over Bluetooth.
- Bluetooth to a controller is twice as quick while macOS has its Game Mode on, that is in full screen. Only then it can carry the vibration, see
  `docs/architecture.md`. Messages of any other length than the ones in `Air.m` can hang the controller until it is reset. Do not try.
- Playing on a device that also has a microphone opens it too, and macOS asks for the permission, unless its input is switched off first, see `deaf`.
- For macOS a DualSense on a cable has one volume for all four channels, the handles too, see `quieter`. Only the user turns it up, with a button.
- Tests take a private aggregate device for headphones, and one with the Mac's own speakers in it twice for a DualSense: four channels. Only the
  process that made it sees it, see `fakeOf`. They never change what is chosen in macOS and leave a real controller alone, see `gInPad`.
- The cursor is captured with `CGAssociateMouseAndMouseCursorPosition`. Every way out of the game has to call `freeMouse`, or the user is left without
  a cursor, and without the shortcuts of macOS in every program, see `Shortcuts.m`.
- A window does not get the release of a key while ⌘ is down, a local event monitor does. So ⌘ alone lets no key go, see `handle:`.
- `CGEventSourceKeyState` asks macOS about the permission to listen to the keyboard, which the app does not have. It is no way to check a key.
- With Shift down AppKit turns the wheel sideways, and `scrollingDelta` follows Natural scrolling, see `wheel:`.
- On a MacBook Fn with an arrow comes as Home, End, Page Up or Page Down, see `plain`.
- A synthetic mouse event has button number 0, so `+[Keys mouse:]` goes by the event type.
- Events of a built-in trackpad have the subtype `NSEventSubtypeTouch`, moves and clicks alike, and come 125 times a second. Checked on a real one.
  A Magic Mouse and an ordinary mouse were not checked.
- `+[NSEvent eventWithCGEvent:]` keeps the event it was given: changing that one later changes both. Tests copy it first.
- Timers do not fire while a block runs on the main queue. Long self-tests run on their own thread or from an `NSTimer`.

## Style

- Objective-C with ARC and plain C, tabs, up to 140 columns: `make format`. No new dependencies without a strong reason.
- Match the code around: short functions, short local names, one comment line that says why and not what.
- Interface texts, code, comments and documents are in English. Interface texts are short and calm: say what happened and what to do. Menu commands
  and buttons use title case, sentences do not.
- User documents are for people who do not program. Do not promise what was not tested.

## Before you say it is done

1. `make` shows no errors and no warnings from `src/`. A known warning comes from `third_party/chiaki-ng/lib/src/remote/rudp.c`.
2. `make test` passes. For new behaviour add a check to `App+SelfTest.m` and a line to `tests/run.sh`. A test prints `FAIL …` when something is
   wrong.
3. `docs/`, `README.md` and `CHANGELOG.md` match what the user sees.
4. Say plainly what was tested and what still needs a real PS5, controller or mouse.
5. Commit, push or publish only when the user asks.
