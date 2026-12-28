# Architecture

One native macOS app in Objective-C, without an Xcode project. A C library, chiaki-ng, talks to the PS5. Everything around it is in `src/`.

```mermaid
flowchart LR
    PS5["PS5"] <-- "home network or internet" --> Lib["chiaki-ng protocol library"]
    Lib --> Player["Player: chosen delay, Apple's hardware decoder"]
    Player --> Window["Mac window"]
    Player --> Files["Screenshots and recordings"]
    Input["Controller, keyboard, mouse"] --> Lib
```

The PS5 has a built-in feature, Remote Play, that streams the game to another device. ConsoleShift speaks the same protocol with the help of the
open-source library [chiaki-ng](https://github.com/streetpea/chiaki-ng). The picture is decoded by the Mac's video chip, and recordings are
saved exactly as they arrived, so the app needs little processor time.

## Folders

| Path | What is there |
|---|---|
| `src/main.m` | Entry point: the log, the library, `--find` |
| `src/App/` | The window, menus and the course of a session. One `App` object split into categories, one file per topic |
| `src/Console/` | Finding and waking the PS5, stored accounts, quality settings, the way to the router |
| `src/Online/` | `PSN` (signing in, the user's consoles, the way to the PS5), `SignIn` (the window with Sony's page), `Web`, `Json` and `Wait` (what chiaki-ng's internet part needs, made with Apple's code), `Fake` (a made-up PSN and PS5 for the tests) |
| `src/Video/` | `Player` shows the stream with a delay, `Sharper` decodes and enlarges it, `Screen`, `Speaker` and `Line` are the short way of Ultra Low, `Recorder` writes the stream to files |
| `src/Input/` | `Mic` (the microphone), `Gamepad`, `Cable` (a DualSense on a USB cable), `Air` (one on Bluetooth), `Feel` (its vibration waits there for its moment), `Keys` (keyboard and mouse), `Games` (ready-made keys), `KeysEditor` (the drawn controller), `Trackpad` (what macOS has set for it), `Shortcuts` (switches off those of macOS during a game) |
| `src/Support/` | The log and `Devices` (speakers and microphones of the Mac) |
| `resources/` | Info.plist, the icon, licences of OpenSSL and Opus |
| `scripts/` | Everything `make` calls, and the drawings |
| `tests/` | Self-test runner and small synthetic clips |
| `third_party/` | Code we did not write, see [THIRD_PARTY.md](../THIRD_PARTY.md) |

## From the PS5 to the screen

1. **Search.** `findPS5` asks the last known address, then the whole network, on UDP port 9302. The answer 200 means on, 620 means rest mode.
   The answer also has the console's number, `host-id`. An account keeps it as `console` and then accepts no other PS5, see `weighAnswer`. The
   address and the number are saved only after the PS5 has let the account in, see `met:with:`.
2. **Waking.** If the PS5 sleeps, `wakePS5` sends a signal with the account's key and the app waits for the answer 200.
3. **Session.** `-[App oneSession:]` starts a chiaki-ng session with the account's keys. The library authenticates, decrypts, puts packets back
   together and restores lost ones.
   Ultra Low Latency, Speed, Balanced and Quality are not saved: `presetNow` compares the settings with the rows of `kPreset`, and what fits none of them is Custom.
4. **Player.** Every complete frame, still compressed, goes to `-[Player pushVideo:size:index:]`. Sound arrives decoded as PCM. Each frame gets
   a place on the stream clock from its number and not from its arrival time, so frames that come in bursts still play evenly.
5. **Delay.** A frame is shown `delay` seconds after its place on the clock. Interruptions shorter than the delay are invisible.
   Sound needs at least 0.1 seconds or it breaks up, so with 0.05 the sound stays at 0.1 and the picture is shown 0.05 earlier, see `early`.
   With **Auto** the app moves the delay itself, see `autoDelay` in `Timing.m`. Every 5 seconds the player says which delay would have shown 99 of
   100 frames in time, and the third worst of the last eight answers counts, so two pauses in 40 seconds change nothing. On made-up networks 95 of
   100 was not enough: Auto went down to 0.05 with up to 1% of frames late on good Wi-Fi, against 0.2% or less with 99.
   **Ultra Low** takes another way, see below.
6. **Screen.** `AVSampleBufferDisplayLayer` decodes on the Mac's video chip, HDR included.
7. **Sharper picture**, when it is on. `Sharper` decodes the frame itself, enlarges the brightness with a Lanczos filter, sharpens the edges with Metal
   and hands the finished frame to the same layer. The layer cannot change from compressed to finished frames in the middle, so the switch
   happens at a keyframe. A finished frame is large, so frames wait compressed and are drawn 0.15 seconds before their time. If it cannot work,
   the player goes back to step 6.

Measured for the sharper picture on an M5 Pro, 1080p to 3600 × 2026 at 60 fps: 3 to 5 ms for a frame, about 2.5 ms of them on the graphics
processor, and 140 MB of memory. Compared with a 4K original, similarity (SSIM) of a drawn test scene grew from 0.957 to 0.974. MetalFX was
tried too and gave 0.939: it adds halos to letters. In photographs without fine lines there is almost no difference.

**Ultra Low.** `AVSampleBufferDisplayLayer` has to be told a time in advance and the sound of macOS wants 0.1 seconds, so here both go another way:

- `Sharper` decodes every frame at once, with or without enlarging it, and `Screen` draws it into a `CAMetalLayer` over the usual picture. The newest frame
  whose time has come wins. The PS5's 60 frames a second and the screen's are never quite the same, so in time every picture would wait for the one
  before it. `judge:` sees that and leaves one frame out. For that macOS has to say when a picture was on the screen, and it stops saying so when the
  layer comes back from the mini window. So the big window gets a new layer then, see `renew`. HDR stays with the usual layer, shown immediately, because macOS fits its brightness to the
  screen and we could not compare that with our own.
- `Speaker` opens the sound device itself and takes pieces of 256 pairs. `Line` keeps the sound by its moment on the Mac's clock, so it follows the
  picture as closely as the device allows, and moves with a short fade when the clocks run apart. It keeps 10 ms in hand, more after a gap.
  If the device does not start, the sound goes the usual way.
- The delay follows `ultraDelay` in `Timing.m`. If the frames of 5 seconds all needed about the same time, there is none. If they came unevenly,
  it goes up at once to what 99 of 100 needed, at most 0.05 s, and down again in steps of 5 ms after three better answers.
- The stream clock, recordings and the last moment do not change. The switch happens at a keyframe, back to the usual way too: the picture in front goes
  when the first frame behind it has its time.
- `threadBegins` puts the library's threads for receiving, decrypting and controller input before other work.

The round trip comes from the packets the PS5 confirms, about one a second, see change 7 in [THIRD_PARTY.md](../THIRD_PARTY.md). Whether the PS5 waits
before it confirms one is not known. The `ultra` test plays a clip through all of this. It has not been tried with a real PS5 yet.

**Recording** writes the compressed frames straight into an MP4 file, so there is no second encoding and no loss. The last moment is a ring of
compressed frames in memory, about 50 MB for 30 seconds at the usual 10 to 12 Mbit/s. A file can only start with a keyframe, so the player asks the console
for one when it needs it.

**Measuring.** The player notes a few numbers about every frame, see `Timing.h`: the gap since the one before, how far it is behind its place in the
stream, its wait in the queue, what is left until it is shown, and the packets lost at that moment, which the library counts. The last 1024
frames are kept, and `timing:then:` sums up any part of them. The real delay is the wait plus what is left. In the `delay` test the screen shows a
frame about 4 ms later than that. The way from the console to the Mac is not in it: the PS5 does not say when it sent a frame.
`make test ONLY=pace` measures the other end, the screen: when every frame of the clip appears, for an even stream, jitter, pauses of 80 and 150 ms
and lost frames, with a delay of 0.15 and 0.05 s, with the sharper picture and without. "Even again" is the time from the last good frame to the
first of five even ones. "Blind" is the longest time the test itself did not look at the screen: above 10 ms the Mac was busy, so measure again.
While somebody watches, `App+Report.m` sums up every second into one line of text and keeps the last 3600 in memory for the connection report.

**On whose side.** `Router` sends an echo request to the router every 20 ms while a session is on. It asks the router of the network card that leads to the
PS5, because the Mac's usual way out may be a VPN. `addWay` in `Timing.m` then looks at every lost or late frame: how long was it waited for, and did
the router leave the Mac without an answer for at least half of that time? If so, both were held up on the way they share. A third of the frames or fewer
means the PS5's side, two thirds or more the Mac's. Only answers slower than 25 ms count, and a lost one only next to another bad one, because some
routers skip a few. If more than a third is missing, there is no verdict. Checked with the answers of a real router recorded during a game: frames lost at
made-up moments while the Wi-Fi was calm were never put on the Mac's side, and of the frames held up by the recorded pauses 99 of 100 were.

**Input** goes the other way. `Gamepad` collects the state of the real controller, adds what `Keys` has pressed and passes a single
`ChiakiControllerState` to the session. Mouse speed becomes the tilt of the right stick: `Moves` measures it over the last 32 ms. With **Quicker
mouse** it takes 16 ms while the mouse sends enough reports. With 16 ms for everything a slow movement lets the stick drop to the centre, and 8 ms
does so half of the time; `make test ONLY=mouse` prints the comparison to `build/test/results/mouse/output.txt`. A press lasts at least 50 ms and
the pause before the next one at least 35 ms, or a game could miss them. Quicker presses wait for their turn, at most two of them, see `step:`.
The mouse and the trackpad are measured apart, each with its own speed and smallest move, and the two tilts are added. macOS marks the events of
a trackpad, see `notice:`. Its tracking speed is already in the movement it reports. The speed up and down counts before the tilt is taken, the
speed while aiming only while L2 is held in the first layout.

Scrolling becomes presses of four keys of its own. One event of a wheel is one notch, however large macOS makes it. Fingers slide, so `slide` in
`Moves.m` cuts their way into steps: the first after 30 points, the next ones after 80 and not sooner than 0.2 s. On a built-in trackpad most of 15
real swipes were 96 to 239 points long and all lasted 45 to 150 ms, so each is one step. What rolls on by itself afterwards is left out. Turning
back drops the presses that still wait.

While the game has the mouse, `Shortcuts.m` switches off the shortcuts of macOS for the whole Mac, and back on while Command is down. The call for it is
private and ends with the process, also when that is killed. If the main thread hangs, another thread switches them on again after two
seconds, or nobody could leave with ⌘Tab.

**Typing.** When a game or the system opens the on-screen keyboard, the PS5 tells the session, and `App+Typing.m` shows a text field. Every change
goes out as the whole text. The PS5 answers with the text it has now, and answers to older changes are skipped. Return accepts the text, Esc
leaves it to the PS5's own keyboard. The console has to be told at the start of a session that we
want this. If two connections in a row end without a picture, the next one goes without it. Through PSN it is never told: there the library's
message for it also asks for the picture, too early, and none comes.

**Voice.** `Mic` opens the audio unit macOS has for calls, which removes noise and echo, and gives out pieces of 10 ms. `App+Mic.m` passes them to the
library, which packs each one into 40 bytes with Opus and sends it together with the two before it, so that a lost packet does no harm. The PS5 is
told once in every session that there is a microphone, and then each time it goes on or off. When it is off, it is closed and not only muted.

For a key that is held, `talkKey:` opens the microphone with the first press. Opening takes a moment and would cost the first word every time, so
between two presses it stays open and the pieces go out as silence. It closes when the game loses the mouse or after 5 minutes. The key is kept
apart from the profiles and never gets into a file with keys, see `addTalk` in `Keys.m`.

**Speakers and microphones.** `Devices.m` lists what macOS offers and tells when something changes, `App+Devices.m` keeps the user's choice by the
UID of the device. If that one is not connected, everything works as if nothing was chosen. The audio unit of `Mic` gets both
devices, because it can take the game out of the voice only if it knows where the game plays. `Player` gives sound to macOS up to 3 seconds ahead, and a
change of device throws that away. So it keeps what has not been played yet and hands it over again, see `soundAgain`.

**Vibration.** PS5 games send it as sound: 3000 pairs of numbers a second, one number for each handle, a piece every 10 ms without a number or a time.
macOS only lets an app say how strong a motor is, so for other controllers `Gamepad` takes the loudness of every 30 ms. It is felt when the frame of
that moment is shown. The effects of the triggers do not wait, they answer the finger.

A DualSense on a USB cable is also a sound device with four channels at 48,000 Hz: two for its speaker or headphones, two for the handles. `Cable`
plays the signal straight into the last two, so nothing has to be set in Audio MIDI Setup, and the microphone of the device stays off. `Feel` keeps the
signal until its moment: every place in it stands for a moment of the Mac's clock, so neither a late piece nor the device's own pace moves the rest.
On made-up networks every tap is felt within 5 ms of its moment as long as the pauses are shorter than the delay, and the signal keeps 48 dB of
distance from everything it should not contain up to 320 Hz.

With the cable the triggers, the light and plain rumble go to the controller in messages of our own, past GameController. In the code of macOS 27.2 every
message to a DualSense also asks for plain rumble, and then the controller does not listen to the signal. After its greeting to a new controller
macOS may send one at any time, so ours are repeated about once a second while the game has the controller. When the session ends, the window goes to
the back or the cable is pulled out, the controller belongs to macOS again.

Over Bluetooth a DualSense is no sound device, but it takes the same signal in messages, and `Air` sends them. Each holds 64 pairs of numbers, one goes
out every 21.33 ms by the Mac's clock, and in silence none does. Measured on a real one (firmware 6.30, macOS 27.2, 27 December 2026):

| | In a window | Full screen, Game Mode |
|---|---|---|
| The controller reports | 67 times a second | 133 times a second |
| Bluetooth takes one message in | 30 ms | less than 21.33 ms |
| Felt after a message, first one | 35 to 75 ms | 53 to 58 ms |
| The same after a second without a break | about 300 ms, they wait in a row | 55 ms |

So `Air` is used only while the controller reports quickly, see `heard:` in `Gamepad.m`, and otherwise everything goes through macOS. Of many changes to
triggers and light only the last one goes out, or they would take the time of the signal. `Feel` keeps the signal here too, but it has to leave 50 ms
ahead and a message is full only when its last pair is there, so it waits at least 0.085 s, over the cable 0.05. Games often send plain rumble next to
the signal, as a copy for simpler controllers. It would switch the signal off, so over Bluetooth it is left out while there is a signal. The cable comes
first, and if messages do not go out ten times in a row, everything goes through macOS again.

Never send the controller a longer message to save time. One of 334 bytes with four blocks did not go out, and after it the controller did not answer
until its reset button was pressed.

`make test ONLY=dualsense` checks this on a real controller, on a cable or on Bluetooth and then in full screen, without a PS5: it plays a tone, and the controller's own motion sensor tells
whether the handles move. On 27 December 2026 it passed over Bluetooth: with a delay of 100 ms the left handle moved 103 ms after the signal came, and
a steady tone had no holes. After a message from macOS the vibration was much weaker for a moment and then came back. On a cable it has not been run
yet.

**Reconnecting.** `-[App view:]` runs sessions one after another until the user leaves. A lost connection is retried, a refusal by the PS5 is
explained and ends the loop.

**Status.** While somebody looks at the account list or at the menu of the menu bar icon, `poll` asks the PS5 every 4 seconds. For the icon alone it
asks every 30 seconds, and up to 5 minutes apart when no PS5 answers. The search through all neighbouring addresses runs only while somebody
looks, so a Mac that is carried to another network does not search there by itself.

## Over the internet

`-[App oneSession:]` gets the PS5 in one of three ways: `search:` on the home network, `ask:` at the address of the home, `call:` through PSN. From there
on the session is the same. Which way it is stands in the account as `way`, nothing means Local.

**At the address of the home** `askPS5` sends one question to UDP port 9302 of that address and to nobody else. Silence says little, because the router may
pass on only what playing needs, so the session is tried anyway. The PS5 needs 9295 (TCP) for the session, 9296 and 9297 (UDP) for picture and input,
9302 (UDP) for its status and for waking. The library's first request goes out as plain text with the account's `regist_key` in it, which is enough to
wake the PS5 but not to get in. That is why the guide recommends PSN.

**Through PSN,** see `PSN.m` and the library's `holepunch.c`:

1. **Key.** The sign-in gives a key for about an hour and another one that renews it. `token:end:` renews early and saves the new pair at once, because
   the old one may be of no use after that. A key that is refused is renewed once more before anything else is tried.
2. **Console.** `psnConsoles` asks for the consoles of the account that have Remote Play on. The chosen one is kept as `duid`.
3. **Way.** `psnReach` opens a line to Sony's push server, makes a session there and calls the console. The console joins, also out of rest mode. Both
   sides then tell each other their addresses through Sony, and send packets to all of them until one gets through. If the PS5 has not joined after
   30 seconds, or no packet got through after 10, the library gives up, and the app calls again, five times in a row at most (`CALLS`). The Mac
   writes to every address of the PS5 before the PS5 hears of the Mac's, see `knock`: some security software lets nobody in, and if the first packet
   on a way is the PS5's, it cuts that way off for good.
4. **Session.** Over this way the PS5 makes a fresh pair of keys, only for this session. Then a second way is looked for, for picture and input. All
   of it takes about half a minute. For 10 seconds of that the library waits for a session id, which the PS5 sends only once the second way is there.

**Connecting again** through PSN takes 40 seconds or more, and for so long the game has no controller. So another picture or frame rate does not end the
session there: `renew` in `App+Hints.m` asks, and `gAsked` holds what the session has now. Right after a session the PS5 does not hear a call. On 28
December 2026 it was called twice about 4 seconds after one, both calls got no answer for 30 seconds, and the next ones did after 3. So `call:` waits
until `gCallWait` seconds after the last session.

A call turns the PS5 on. So its status is not asked for in the account list, and when the PS5 goes to rest or is turned off while somebody watches, the
app goes back to the list instead of connecting again.

The library was written for curl, json-c, libevent and miniupnpc. They would have to be built and shipped with the app, so `Web.m`, `Json.m` and `Wait.m`
offer the few calls it makes and do the work with `NSURLSession`, `NSJSONSerialization` and `poll`. A WebSocket of macOS has no file descriptor to wait
for, so `Web` writes a byte into a pipe for every message. `psnReach` works on a thread that can be left alone: the library waits up to half a
minute at a time, and after some failures forever.

**Tested** with `Fake`: a small HTTP and WebSocket server, a STUN server and the PS5's end of the way, all on 127.0.0.1. It checks what it is asked and
answers as Sony's servers do according to the library. The tests `psn`, `psn-asleep`, `online` and `online-psn` cover signing in, renewing, several consoles, no
connection, a PS5 that does not come, one that no packet reaches, one that says nothing after that, and who writes first. On 27 and 28 December 2026 it
was tried with a real account and PS5, from the network at home with a VPN on. Signing in, the call and the session worked. The way was found only
sometimes, because the Mac's security software cut the one at home off. With `knock` both ways went over the network at home at the first try. No
picture came as long as the app asked for the PS5's keyboard, see **Typing** above. Without that the PS5 opened the stream, with packets of 1454 bytes.
Then the app itself often ended it after 0.1 s: it had waited 15 seconds for a picture, but counted them from before the second way, see `pictureLost`.
Since that was put right the picture comes, also when it takes 17 seconds: 1080p HDR at 60 fps, with the frames going over the network at home.

## Threads

| Queue or thread | What runs there |
|---|---|
| Main | Windows, menus, `Keys`, the account list |
| `ctl` | The session loop. It blocks for as long as you watch |
| Library threads | Callbacks at the top of `App+Session.m`. They hand the data over and return at once |
| `player` | Everything inside `Player` and `Recorder` |
| Video Toolbox and Metal threads | Decoding and drawing inside `Sharper`. Finished frames go back to `player` |
| `screen` | Drawing for Ultra Low, see `Screen.m` |
| `speaker` | Opening and closing the sound device for Ultra Low. Its own thread only takes from `Line`: no locks, no memory, no Objective-C |
| `pad`, `pad.fx` | Controller state, vibration and triggers |
| Thread of the controller's sound device | `play` in `Cable.m`. It takes the vibration from `Feel`: no locks, no memory, no Objective-C |
| `pad.air` | Messages to a DualSense on Bluetooth, see `Air.m`. One can take several milliseconds |
| `status` | The PS5 status on the account screen |
| `psn` | Looking for a way to the PS5 through PSN, a new thread for every call, see `Reach` in `PSN.m` |
| `mic` | Opening the microphone, packing and sending the voice. The audio thread of macOS only copies samples into a ring |

`gSession` exists only while `gLive` is true. State shared between threads is `atomic`.

## Where data is stored

| What | Where |
|---|---|
| Accounts and keys, also the ones of PSN | `~/Library/Application Support/local.ps5-view/accounts.plist`, permissions 0600 |
| Settings | `defaults read local.ps5-view` |
| Captures | `~/Movies/ConsoleShift` |
| Log | `$TMPDIR/consoleshift.log` and two older ones |

`local.ps5-view` is the app's first name. Changing it would make every user lose accounts and settings.

## What we learned about the PS5

Measured on one PS5 on 2026-12-25 with this app. Another model or system version may behave differently.

- **No 4K or 1440p.** The console ends the session with "AvCap failed to initialize video". 1080p works, with and without HDR.
- **No more than 60 fps.** Asked for 80, 100 or 120, it sends 30.
- **It chooses the bitrate itself.** Asked for up to 100 Mbit/s, it mostly sends 10 to 12.
- **It stays busy for about 8 seconds** after a session. A new connection is refused during that time, so the app waits and does not say that someone
  else is connected.
- **It hides its own keyboard while the Mac has a text field.** Turning the request down (`chiaki_session_keyboard_reject`) does not cancel
  anything: the console shows its keyboard with the text typed so far. Tried in the search of the home screen on 2026-12-26.
- **GTA VI tells through the triggers that the player drives.** On foot both are free (effect 0x05). In a vehicle that stands or starts, both
  have a light resistance all the way (0x21, `ff03` and zeros). Under way the gas has it in zone 7 alone, the brake at least in zones 7 to 9 or
  not at all, and the gas can be free for a moment. Seen on 2026-12-26 in a car, on a jet ski, on a scooter and on a moped. A gun on foot is
  different: the gas trigger has the weapon effect (0x25), seen twice. Not known yet: other vehicles and other weapons. See `carSign`.
- **Free triggers do not mean on foot.** A moped that stands with its engine on has them too, until it gets gas. So `weigh` in `Gamepad.m` takes
  the player for out only after △, with a gun in hand, or if two seconds of gas change nothing. Getting on a moped that is already running
  gives no sign at all, there the user has to press T. Vibration does not tell the two apart.
- For this a game with two layouts is started as a DualSense session even without a controller. The log keeps the trigger effects, the strength
  of the vibration, and at every change how long ago △ was pressed and how long gas and brake were held.
- **It decides on DualSense effects at the start.** They come only if the session began as a DualSense session. That is why the controller should be
  connected first.
