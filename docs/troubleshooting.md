# Troubleshooting

## Connecting

| What you see | What to do |
|---|---|
| **PS5 not found** | Check that it is on and on the same network. Allow ConsoleShift in System Settings → Privacy & Security → Local Network. A guest Wi-Fi network usually hides devices from each other. A VPN on the Mac can hide them too |
| Still not found | Enter the PS5 address: on the console, Settings → Network → Connection Status → View Connection Status |
| **This is not the PS5 the account was added on** | Another PS5 answered, for example at a friend's home. Turn yours on. If you have a new PS5, add the account again |
| **The PS5 is busy** | It is closing the last connection, that takes about 10 seconds, or another device is connected. ConsoleShift keeps trying |
| The PS5 refuses the account | Another account is probably signed in on the console. Switch to the one you chose in the list |
| The PS5 does not turn on | Turn on both [rest mode settings](getting-started.md#turn-the-ps5-on-from-the-mac). It works from rest mode only |
| "Connection lost, reconnecting…" again and again | A VPN on the Mac can get in the way. If you may, disconnect it while you play |
| The nickname is not found | Check the spelling: it is the Online ID, not the e-mail. Or [find the ID yourself](getting-started.md#find-the-account-id-yourself) |
| The code is not accepted | Every code works once and for a short time. Choose Link Device again. The PS5 must be signed in to the same account |

To see what the app sees on the home network, run this. It prints whether the PS5 was found, its address, and 200 (on) or 620 (rest mode):

```bash
/Applications/ConsoleShift.app/Contents/MacOS/ConsoleShift --find
```

## Away from home

First of all, does the account say **Online** in the list? How it is set up is in [Play away from home](getting-started.md#play-away-from-home).

| What you see | What to do |
|---|---|
| **The PS5 isn't on the network** | The account is on **Local**. Choose **Online: PSN** in the list next to its name |
| **PSN knows no PS5 with Remote Play** | On the PS5 sign in with this account and turn on Settings → System → Remote Play → Enable Remote Play |
| **The PS5 didn't answer to a call through PSN** | It is switched off, has no internet, or sleeps without the two [rest mode settings](getting-started.md#turn-the-ps5-on-from-the-mac). Out of rest mode it may need more than one call |
| **A VPN is on, and it often gets in the way** | Turn it off before you press Connect. Through a VPN a direct way to the PS5 is found only by luck. At home choose **Local** |
| **No direct way leads to it from this network** | The network you are in does not let it through. Try the hotspot of a phone, or a home address |
| **The picture doesn't get through from this network** | The same |
| The TV says again and again that a device was connected and disconnected | The PS5 lets ConsoleShift in, but the picture finds no way. After the fifth try the app says what to do |
| **The PSN sign-in is over** | Press Connect and sign in again. PSN ends sign-ins from time to time |
| **This was another PSN account** | Every account in the list needs its own sign-in. Sign in with the one this row was added with |
| Sony's page does not load or does not accept a passkey | Press **Use My Browser…** in the same window |
| **The PS5 at your home doesn't answer** | Check the four ports in the router. The address may have changed: at home choose **Home Address…** and press **Find** |
| The picture stutters | Choose 720p and a longer delay. What counts is how much your internet at home can send, not how much it receives |

## Playing

| What you see | What to do |
|---|---|
| The picture works, but the game ignores the keyboard or the controller | Look at the account you connected with. It has to be the one the game is running under: press ⌘L and choose it in the list |
| Keys do nothing | Press ⌘K while watching. The cursor has to disappear |
| No text field when the PS5 opens its keyboard | Check that Keyboard → Type Text on the PS5 has a tick, then connect again. Some games draw a keyboard of their own, there use the controller |
| The car does not drive with W | Press **T**: the corner has to say **Driving**. If W shoots on foot, press **T** again |
| The game reacts late | Choose a shorter delay or **Ultra Low** in the View menu, see [Delay while playing](controls.md#delay-while-playing) |
| The DualSense vibrates weakly on a USB cable | For macOS the controller is also a speaker, and its volume counts for the vibration too. ConsoleShift offers **Turn Up** when it notices. By hand: choose the controller in System Settings → Sound → Output, move the volume to the right, then choose your speakers again |
| The sound of the Mac comes from the controller | Choose your speakers in System Settings → Sound → Output. The game stays on the ones it was on |
| Friends don't hear you | The microphone over the picture has to be blue: press ⌘T. If you hold a key to talk, the corner has to say **Microphone on**. Check which microphone is chosen in Sound → Input, and on the PS5 that you joined the chat and are not muted there |
| Friends hear you too quietly | With the microphone on, open Settings → Sound → Microphone → Adjust Microphone Level on the PS5 and move the slider to the right |
| "The microphone is not allowed" | Turn on ConsoleShift in System Settings → Privacy & Security → Microphone, then press ⌘T again |
| macOS asks about the microphone again | This happens after every new build, because macOS takes it for a new app |

## The app itself

| What you see | What to do |
|---|---|
| The menu bar icon is missing | Look behind **«** in the menu bar, and check that **ConsoleShift → Show in Menu Bar** is on |
| The question about rest mode comes every time | Tick **Do this every time** in it, or choose in **ConsoleShift → When You Finish Playing** |
| The PS5 goes into rest mode when you quit | Choose **Leave the PS5 On** or **Ask About Rest Mode** in **ConsoleShift → When You Finish Playing** |
| The app stays open after you close the window | That is the menu bar icon. Quit with ⌘Q, or [turn the icon off](getting-started.md#the-menu-bar-icon) |

## Picture and sound

| What you see | What to do |
|---|---|
| The picture stutters | Choose a longer delay or **Auto** in the View menu, or raise it little by little with **Custom** there, or 720p in the Quality menu. Connect the PS5 to the router with a cable |
| Letters look soft in a large window | Press ⌘E for Sharper Picture. Pressing it again shows the difference |
| Black bars above and below the picture in full screen | The PS5's picture is wider than the screen of a MacBook. Nothing is missing |
| Colours look pale | Choose 1080p without HDR in the Quality menu |
| Some apps and scenes are black | The PS5 blocks streaming of films and of scenes that a game protects. ConsoleShift cannot change this |
| No sound | Look at the volume slider under the account list, at Sound → Mute, and at the device chosen in Sound → Output |

**What is wrong with the connection?** Press ⌘I while watching. The corner of the picture shows, for example, `60 fps   12 Mbit/s   lost 0   late 14`:

- **fps** and **Mbit/s**: frames and data that arrived over the last 2 seconds. Less than 60 fps means that the stream itself has gaps.
- **lost**: frames of the last 10 seconds that never arrived. A lower quality or a cable helps.
- **late**: frames of the last 10 seconds that arrived after their time to be shown. A longer delay helps.

A number other than zero is orange. Screenshots and recordings stay clean, and the mini window has no room for the numbers.

**What exactly is wrong?** ⇧⌘I shows more, measured over the last 10 seconds. A dash means that there is nothing to measure, or not yet.

| Number | What it means |
|---|---|
| Frames | Frames per second, or **paused** if none came for half a second |
| Lost, late | The same two numbers as in the short line |
| Between frames | Usually 17 ms at 60 fps. The second number is the longest pause |
| Jitter | How far frames come behind their time. If it is larger than the chosen delay, some are shown late: choose a longer one |
| Decode, draw | How long the Mac needs for a frame, with Ultra Low or Sharper Picture. Otherwise macOS does it and does not say |
| Lost packets | Small pieces lost on the way. A few do no harm, they are restored |
| Mac to router | From the Mac to the router and back, and the longest time or the number of lost answers. A dash means that the router does not answer |
| Trouble | On whose side frames got lost or held up, see below |
| Round trip | From the Mac to the PS5 and back, as quickly as the PS5 answers. Measured about once a second |
| Needed here | The shortest delay that shows 99 of 100 frames in time on this network. It comes after about 45 seconds, and one or two long pauses in 40 seconds do not change it |
| Real delay | From the moment a frame reaches the Mac until it is shown |
| To spare | What is left of the delay when a frame is ready. Close to 0 means that the delay is too short |
| In the queue | How long a frame waits for the Mac. More than a few ms means that the Mac is busy |

For Between frames, Jitter, Decode, draw, To spare and In the queue, 95 of 100 frames do as well as the number or better.

**On whose side is the trouble?** The picture goes from the PS5 to the router and from there to the Mac. While you watch, ConsoleShift sends the router
a small echo request 50 times a second. If frames get lost or late while the router answers quickly, the trouble is on the other side.

- **On the PS5's side**: between the PS5 and the router, or in the PS5 itself. Connect the PS5 to the router with a cable.
- **On the Mac's side**: between the Mac and the router. An access point the Mac's Wi-Fi comes from belongs to this side. Over Wi-Fi, turn AirDrop off in
  Control Center while you play: it can stop the Mac's Wi-Fi for almost 0.1 seconds, twice a second. A cable to the Mac helps most.
- **On both sides**: some of the frames here, some there.

One lost frame proves little. Look at it for a few minutes, or save a connection report.

**How do I compare a cable with Wi-Fi?** Play for five minutes each way, then choose View → Save Connection Report…. The file opens in Numbers or
Excel and has one line for every second of the last hour of watching, until you quit ConsoleShift. It holds only numbers: no names, accounts,
addresses or dates. ConsoleShift does not send it anywhere.

| Column | What it means |
|---|---|
| `run` | 1 for the first connection, 2 for the next one, and so on |
| `elapsed_ms` | Time since the first frame of this connection |
| `phase` | `start` for the first 5 seconds, then `steady`, or `paused` if no frames came for half a second |
| `height`, `hdr`, `fps_target`, `sharp`, `delay_ms` | The picture and the settings at that moment. 1 means on |
| `real_delay_ms`, `spare_p95_ms`, `jitter_p95_ms`, `queue_p95_ms` | Real delay, To spare, Jitter and In the queue from the table above |
| `rx_fps`, `rx_mbps` | Frames and megabits that arrived in this second |
| `gap_p95_ms`, `gap_max_ms` | Between frames: 95 of 100, and the longest |
| `lost`, `late`, `packet_loss_pct` | Lost frames, late frames, share of lost packets |
| `round_trip_ms` | Round trip from the table above |
| `needed_ms` | The delay that would have shown 99 of 100 frames of this second in time |
| `auto` | 1 when Auto chooses the delay |
| `router_ms`, `router_max_ms`, `router_lost` | Mac to router: the usual time, the longest one, answers that never came |
| `side` | `ps5`, `mac` or `both` if frames got lost or late in this second, see Trouble above |
| `ultra` | 1 with Ultra Low |
| `decode_p95_ms`, `draw_p95_ms` | How long the Mac needed to decode and to draw a frame, for 95 of 100. Empty if macOS does it |

An empty place means that there was nothing to measure.

## Reporting a problem

Say which build you have: **ConsoleShift → About ConsoleShift** shows the version and when it was built. The bottom right corner of the account list
and the first line of the log say the same.

The log of the last launch is in the temporary folder:

```bash
open -R "$TMPDIR/consoleshift.log"
```

While you watch, a line with `TIME` comes every 5 seconds. For example, `real delay 150.2 ms` is the time from a frame's arrival at the Mac to the
screen, and `40.0 ms behind the stream` means that a delay shorter than that shows some frames late. The line with `WAY` after it is about the router.

It has no keys or account IDs and no address on the internet, but it does have the address of your PS5 inside your home. Look through it before you
publish it. Never attach `accounts.plist`: it opens your console.
