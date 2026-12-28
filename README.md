<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>
<h1 align="center">ConsoleShift</h1>
<p align="center">Play your PS5 games on your Mac, at home or online, with a controller or a keyboard and mouse.</p>
<p align="center"><a href="https://github.com/watscho/consoleshift/releases/latest/download/ConsoleShift.dmg"><b>Download for Mac</b></a></p>
<p align="center">Free. For Macs with an Apple chip (M1 or newer) and macOS 26 or newer.</p>

![A game in the ConsoleShift window with the sound and capture buttons](docs/images/watching.png)

The game runs on your PS5, and you see and play it in a window on your Mac. You need no cable between them and no extra device.

- **Play online:** sign in to PSN once and reach your PS5 at home over the internet, even when it is in rest mode.
- **Sharp and smooth:** up to 1080p HDR at 60 frames per second.
- **Controller:** a DualSense works with vibration, adaptive triggers and touchpad. Many other controllers work too.
- **Keyboard and mouse:** ready-made keys for more than 60 games, and you can change every one of them.
- **Screenshots and recordings,** also of a moment that has just passed.
- **Voice chat** with the Mac's microphone.
- **Turn the PS5 on** from the Mac, and put it in rest mode when you are done.

## Install

1. [**Download ConsoleShift**](https://github.com/watscho/consoleshift/releases/latest/download/ConsoleShift.dmg), open the file and drag
   **ConsoleShift** to **Applications**.
2. Open it from Applications. macOS blocks it the first time, because the app is not signed with a paid Apple developer account. Press **Done**, open
   **System Settings → Privacy & Security**, scroll down and press **Open Anyway**.
3. When macOS asks about devices on your local network, press **Allow**. Without it the app cannot find the PS5.

## Connect your PS5

You do this once, at home, with the Mac and the PS5 on the same network.

1. In ConsoleShift press **Add Account…** and type any name.
2. Type your PSN nickname and press **Find by Nickname**. This can take up to a minute.
3. On the PS5 open **Settings → System → Remote Play**, turn it on and choose **Link Device**. The TV shows 8 digits.
4. Type them into ConsoleShift and press **Add**.

Now press **Connect** and play. Choose the account that the game is running under, the game does not react to the others.

If something does not work, look into [Troubleshooting](docs/troubleshooting.md).

## Play

| | |
|---|---|
| **With a controller** | Connect it to the Mac by Bluetooth or cable |
| **With a keyboard and mouse** | Press **⌘K** while you see the game, and ⌘K again to stop |
| **Choose the keys for your game** | In the list next to **Keyboard** on the first screen |
| **Change the keys** | Press **⌘,** then click a button on the drawing and press a key |
| **The picture stutters** | Choose a longer delay in the **View** menu, or **Auto** |

![The keyboard and mouse window: a drawn controller with a key next to every button](docs/images/keyboard.png)

Some online games treat a keyboard that acts as a controller as cheating. Check the rules of the game before you use it in competitive matches.

## Play online

When you are not at home, ConsoleShift reaches your PS5 over the internet:

1. While you are at home, add your account as above. On the PS5 turn on [both settings for rest mode](docs/getting-started.md#turn-the-ps5-on-from-the-mac),
   and leave it on or in rest mode.
2. In the list next to your account choose **Online: PSN** and sign in on Sony's own page. You do this once.
3. Press **Connect**. After about half a minute the game is there.

Online is new. It works with a real PS5, but so far it was only tried on the network at home, so try it before you travel.
[Everything about playing online](docs/getting-started.md#play-away-from-home)

## Privacy

The picture, the sound and your buttons go straight between your PS5 and your Mac. The app does not read or keep your PlayStation
password, and it has no analytics. [Everything about privacy](docs/privacy.md)

## More

- [Getting started](docs/getting-started.md): the full guide
- [Controls](docs/controls.md): all shortcuts and keys
- [Troubleshooting](docs/troubleshooting.md): when something does not work
- [What is new](CHANGELOG.md) and [all versions](https://github.com/watscho/consoleshift/releases)
- For developers: [build it yourself and contribute](CONTRIBUTING.md), [how it works](docs/architecture.md), [third-party code](THIRD_PARTY.md)

ConsoleShift is open source under [AGPL-3.0](LICENSE) with the OpenSSL exception. PlayStation, PS5 and DualSense are trademarks of Sony Interactive
Entertainment, which has no connection to this project. The game on the first picture is drawn for this page.
