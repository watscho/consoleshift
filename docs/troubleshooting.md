# Troubleshooting

## Building

| What you see | What to do |
|---|---|
| `make: command not found` or a window about developer tools | Run `xcode-select --install`, wait until it finishes, try again |
| `Missing …/libcrypto.a` or `…/libopus.a` | Run `make setup` |
| `make setup` asks for Homebrew | Install it from <https://brew.sh>, then run `make setup` again |
| Homebrew is not in `/opt/homebrew` | `make BREW=/path/to/homebrew` |

## Connecting

| What you see | What to do |
|---|---|
| **PS5 not found** | Check that it is on and on the same network. Allow ConsoleShift in System Settings → Privacy & Security → Local Network. A guest Wi-Fi network usually hides devices from each other. A VPN on the Mac can hide them too |
| Still not found | Enter the PS5 address: on the console, Settings → Network → Connection Status → View Connection Status |
| **The PS5 is busy** | It is closing the last connection, that takes about 10 seconds, or another device is connected. ConsoleShift keeps trying |
| The PS5 refuses the account | Another account is probably signed in on the console. Switch to the one you chose in the list |
| The PS5 does not turn on | Turn on both [rest mode settings](getting-started.md#turn-the-ps5-on-from-the-mac). It works from rest mode only |
| "Connection lost, reconnecting…" again and again | A VPN on the Mac can get in the way. If you may, disconnect it while you play |
| The nickname is not found | Check the spelling: it is the Online ID, not the e-mail. Or [find the ID yourself](getting-started.md#find-the-account-id-yourself) |
| The code is not accepted | Every code works once and for a short time. Choose Link Device again. The PS5 must be signed in to the same account |

To see what the app sees, run this. It prints whether the PS5 was found, its address, and 200 (on) or 620 (rest mode):

```bash
/Applications/ConsoleShift.app/Contents/MacOS/ConsoleShift --find
```

## Playing

| What you see | What to do |
|---|---|
| The picture works, but the game ignores the keyboard or the controller | Look at the account you connected with. It has to be the one the game is running under: press ⌘L and choose it in the list |
| Keys do nothing | Press ⌘K while watching. The cursor has to disappear |
| No text field when the PS5 opens its keyboard | Check that Keyboard → Type Text on the PS5 has a tick, then connect again. Some games draw a keyboard of their own, there use the controller |
| The car does not drive with W | Press **T**: the corner has to say **Driving**. If W shoots on foot, press **T** again |
| The game reacts late | Choose a shorter delay in the View menu, see [Delay while playing](controls.md#delay-while-playing) |
| Friends don't hear you | The microphone over the picture has to be blue: press ⌘T. Check the input in System Settings → Sound, and on the PS5 that you joined the chat and are not muted there |
| Friends hear you too quietly | With the microphone on, open Settings → Sound → Microphone → Adjust Microphone Level on the PS5 and move the slider to the right |
| "The microphone is not allowed" | Turn on ConsoleShift in System Settings → Privacy & Security → Microphone, then press ⌘T again |
| macOS asks about the microphone again | This happens after every new build, because macOS takes it for a new app |

## The app itself

| What you see | What to do |
|---|---|
| The menu bar icon is missing | Look behind **«** in the menu bar, and check that **ConsoleShift → Show in Menu Bar** is on |
| The app stays open after you close the window | That is the menu bar icon. Quit with ⌘Q, or [turn the icon off](getting-started.md#the-menu-bar-icon) |

## Picture and sound

| What you see | What to do |
|---|---|
| The picture stutters | Choose a longer delay in the View menu, or raise it little by little with **Custom** there, or 720p in the Quality menu. Connect the PS5 to the router with a cable |
| Letters look soft in a large window | Press ⌘E for Sharper Picture. Pressing it again shows the difference |
| Colours look pale | Choose 1080p without HDR in the Quality menu |
| Some apps and scenes are black | The PS5 blocks streaming of films and of scenes that a game protects. ConsoleShift cannot change this |
| No sound | Look at the volume slider under the account list and at Sound → Mute |

**What is wrong with the connection?** Press ⌘I while watching. The corner of the picture shows, for example, `60 fps   12 Mbit/s   lost 0   late 14`:

- **fps** and **Mbit/s**: frames and data that arrived over the last 2 seconds. Less than 60 fps means that the stream itself has gaps.
- **lost**: frames of the last 10 seconds that never arrived. A lower quality or a cable helps.
- **late**: frames of the last 10 seconds that arrived after their time to be shown. A longer delay helps.

A number other than zero is orange. Screenshots and recordings stay clean, and the mini window has no room for the numbers.

## Reporting a problem

The log of the last launch is in the temporary folder:

```bash
open -R "$TMPDIR/consoleshift.log"
```

It has no keys or account IDs, but it does have the address of your PS5 at home. Look through it before you publish it. Never attach
`accounts.plist`: it opens your console.
