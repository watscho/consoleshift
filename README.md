<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>
<h1 align="center">ConsoleShift</h1>
<p align="center">Play games from your PS5 on your Mac with a keyboard, mouse or controller, over your home network.</p>

![A game in the ConsoleShift window with the sound and capture buttons](docs/images/watching.png)

ConsoleShift is a small open-source Mac app. It shows the picture and sound of your own PlayStation 5 over your home network and sends your
controller, keyboard and mouse back to it. There is no capture card, no HDMI cable and no sign-in to PlayStation Network.

## What it can do

- **Picture:** up to 1080p HDR at 60 frames per second. The PS5 does not stream 4K to it, [here is why](docs/architecture.md#what-we-learned-about-the-ps5).
- **Sharper picture:** clearer letters and edges when 1080p is enlarged to the size of your screen.
- **Full screen without black bars** on a MacBook, if you like: the picture fills the screen and loses a little on the left and right.
- **Delay of your choice:** 0.15 seconds to start with, or anything from none to 3 seconds, which hides Wi-Fi glitches. **Auto** finds the
  shortest one your network allows.
- **Speed, Balanced or Quality:** one choice sets the picture and the delay together. Your own settings are kept as Custom.
- **Controller:** a DualSense connected to the Mac works with its sticks, touchpad, motion, vibration and adaptive triggers. With a USB cable
  the vibration is felt the way the PS5 sends it, and in full screen over Bluetooth too. Other controllers that macOS supports work too,
  without the DualSense effects.
- **Keyboard and mouse:** ready-made keys for more than 60 games, from GTA and Elden Ring to God of War and Skyrim. Change any of them
  on a drawing of the controller, make your own profile, or save one to a file for a friend. In GTA VI the keys change to driving by
  themselves when you get into a car.
- **Typing:** when the PS5 asks for text, type it on the Mac.
- **Voice chat:** talk with the Mac's microphone. One button turns it on and off, or you are heard only while you hold a key.
- **Speakers, headphones and microphone** of your choice, only for the game.
- **Capture:** screenshots, recording, saving the last moment after something great has already happened, and sharing it.
- **Connection numbers:** frames, speed and losses in a corner of the picture (⌘I), to see whether the network keeps up. More of them with ⇧⌘I.
- **Mini window:** a small picture that stays on top while you do something else.
- **Power:** see whether the PS5 is on, turn it on and put it in rest mode from the Mac, also when you quit.
- **Menu bar icon:** the same and connecting, without opening the window.
- **Several PlayStation accounts** in one list.

## What you need

- a Mac with Apple silicon (M1 or newer) and macOS 26 or newer
- a PS5 on the same home network, best connected by cable
- only if you build the app yourself: [Homebrew](https://brew.sh) and Apple's command line tools (`xcode-select --install` in Terminal)

## Install

1. Download [**ConsoleShift.dmg**](https://github.com/watscho/consoleshift/releases/latest/download/ConsoleShift.dmg), open it and drag
   **ConsoleShift** to **Applications**.
2. Open ConsoleShift from Applications. The app is not signed with an Apple developer account, so macOS blocks it the first time. Press
   **Done**, open **System Settings → Privacy & Security**, scroll down and press **Open Anyway**.
3. When macOS asks about devices on your local network, press **Allow**.

All versions are on the [Releases](https://github.com/watscho/consoleshift/releases) page.

### Build it yourself

Your Mac can also build the app from the source with two commands. Then macOS does not block it.

1. Get the code: press the green **Code** button on this page, then **Download ZIP**, and open the downloaded file.
2. Open **Terminal**, type `cd` and a space, drag the unpacked folder into the window and press Return.
3. Check the Mac and install the two libraries the build needs. If something is missing, the command says what to do.

   ```bash
   make setup
   ```

4. Build the app and put it into Applications:

   ```bash
   make install
   ```

5. Open **ConsoleShift** from Applications. When macOS asks about devices on your local network, press **Allow**.

If a step fails, see [Troubleshooting](docs/troubleshooting.md).

## Connect your PS5

You do this once for every PlayStation account.

1. In ConsoleShift press **Add Account…** and type a name for the list.
2. Type your PSN nickname and press **Find by Nickname**. The app finds the account ID it needs, this can take up to a minute.
3. On the PS5, signed in to the same account, open **Settings → System → Remote Play**, turn it on and choose **Link Device**.
4. Type the 8 digits from the TV into ConsoleShift and press **Add**.

Now press **Connect**. To play and not only watch, choose the account that the game is running under: a game started by another account does
not react to your keys and buttons. The full guide with pictures is in [Getting started](docs/getting-started.md).

## Play

| | |
|---|---|
| Controller | Connect a DualSense to the Mac by Bluetooth or with a USB cable, then press Connect |
| Keyboard and mouse | Press **⌘K** while watching, and ⌘K again to stop |
| Keys for your game | Choose it next to **Keyboard** on the first screen, or press ⌘1 to ⌘9 while playing |
| Change the keys | Press **⌘,** then click a button on the drawing and press a key. **Set All Keys** goes through all of them |

![The keyboard and mouse window: a drawn controller with a key next to every button](docs/images/keyboard.png)

Some online games treat a keyboard that acts as a controller as cheating. Check the rules of the game before you use it in
competitive matches.

All keys and shortcuts are in [Controls](docs/controls.md).

## How it works

```mermaid
flowchart LR
    PS5["PS5"] <-- "home network" --> Lib["chiaki-ng protocol library"]
    Lib --> Player["Player: chosen delay, Apple's hardware decoder"]
    Player --> Window["Mac window"]
    Player --> Files["Screenshots and recordings"]
    Input["Controller, keyboard, mouse"] --> Lib
```

The PS5 has a built-in feature, Remote Play, that streams the game to another device. ConsoleShift speaks the same protocol with the help of the
open-source library [chiaki-ng](https://github.com/streetpea/chiaki-ng). The picture is decoded by the Mac's video chip, and recordings are
saved exactly as they arrived, so the app needs little processor time. The details are in [Architecture](docs/architecture.md).

## Privacy

- The game picture, sound and buttons travel only between your PS5 and your Mac.
- The microphone is off until you turn it on. If you talk by holding a key, it stays open between two presses while you play, but only silence goes
  out. Your voice goes only to your PS5, which passes it to the voice chat. ConsoleShift does not store it.
- ConsoleShift never asks for your PlayStation password.
- The keys that open your PS5 are stored only on your Mac, readable only by you: `~/Library/Application Support/local.ps5-view/accounts.plist`.
- The only request to the internet is the ID lookup: **Find by Nickname** opens psntools.com in the background and sends it the nickname
  you typed. You can skip it and [enter the ID by hand](docs/getting-started.md#find-the-account-id-yourself).
- While you watch, the Mac also sends small echo requests to your router, to see on whose side a bad connection is. They stay in your home.
- There are no analytics and no update checks.

## Documentation

| | |
|---|---|
| [Getting started](docs/getting-started.md) | First launch, accounts, rest mode |
| [Controls](docs/controls.md) | Shortcuts, keyboard layouts, controller |
| [Troubleshooting](docs/troubleshooting.md) | PS5 not found, stutter, refusals |
| [Architecture](docs/architecture.md) | How the app is built and what we learned about the PS5 |
| [Third-party code](THIRD_PARTY.md) | Everything we did not write: origin, version, licence, changes |
| [Contributing](CONTRIBUTING.md) | Building, testing and sending changes |

## Licence

[AGPL-3.0](LICENSE) with the OpenSSL exception, the same as chiaki-ng. If you give the app to someone, give them the source code too:
`make package` puts both into one archive.

PlayStation, PS5 and DualSense are trademarks of Sony Interactive Entertainment, which has no connection to this project.
The game on the picture above is drawn for this page.
