# Getting started

Install the app first: see [Install](../README.md#install).

## First launch

macOS asks whether ConsoleShift may find devices on your local network. Press **Allow**, otherwise it cannot see the PS5. If you pressed Don't
Allow, turn it on in **System Settings → Privacy & Security → Local Network**.

## Add your account

The app needs two things: the number of your PlayStation account and a one-time code from the PS5. It does not need your password. Do this at home,
on the same network as the PS5, also if you want to play [away from home](#play-away-from-home) later.

![The Add Account window](images/add-account.png)

1. Press **Add Account…** and type any name for the list.
2. Type your PSN nickname (Online ID) and press **Find by Nickname**. The account ID appears by itself, this can take up to a minute.
3. On the PS5 sign in to the same account. Open **Settings → System → Remote Play**, turn on **Enable Remote Play** and choose
   **Link Device**. The TV shows 8 digits.
4. Type them into ConsoleShift and press **Add** while the digits are still on the TV.

Add the other people who play on this PS5 in the same way. If the PS5 is not found, ConsoleShift asks for its address: it is on the PS5 in
**Settings → Network → Connection Status → View Connection Status**.

### Find the account ID yourself

Use this if the lookup does not find you or you do not want to use psntools.com.

1. In Chrome open <https://id.sonyentertainmentnetwork.com/id/management_ca/>, sign in and open your PSN profile.
2. Press ⌥⌘I, choose the **Network** tab and reload the page.
3. Type `users/` into the Filter field. The long number after `users/` in the request address is your ID. Paste it into ConsoleShift.

> The same tab also shows `Authorization`, `token` and `npsso`. They open your account: never show them to anyone and never paste them anywhere.

## Watch

![The account list with quality, delay and sound settings](images/accounts.png)

Press **Connect**. If the PS5 is in rest mode, ConsoleShift turns it on first. If another account is active on the
console, the PS5 may refuse: choose that account in the list, or switch on the PS5. To play and not only watch,
choose the account that the game is running under.

- **Quality:** the first list sets picture, delay and Sharper Picture at once:

  | | Picture | Delay | Sharper Picture | For |
  |---|---|---|---|---|
  | **Speed** | 1080p, 60 fps | 0.05 seconds | off | Playing with a cable |
  | **Balanced** | 1080p, 60 fps | 0.15 seconds | off | Everything else, chosen at the start |
  | **Quality** | 1080p, 60 fps, with HDR if the screen with the window can show it | 0.15 seconds | on | A large window |

  Change anything by hand and the list says **Custom**. Your last own settings are kept, so you can try the others and come back. The same list is in
  the Quality menu. While you watch, the menu says if the picture has to reconnect for a moment.
- The two lists next to it set the picture alone: choose 720p for weak Wi-Fi.
- **Delay:** 0.15 seconds suits both playing and watching. If the picture stutters, choose more: 1 second hides nearly all Wi-Fi glitches.
  Or choose **Auto**, and ConsoleShift looks for the shortest delay your network allows, see [Delay while playing](controls.md#delay-while-playing).
  The scale next to the list sets any other delay from 0.05 to 3 seconds. It is also in the View menu as **Custom** and works while you watch.
- **Sharper Picture** (⌘E, in the View menu): letters and edges look clearer when the window is larger than the PS5's 1080p. It is not 4K:
  details that the PS5 did not send cannot appear. It takes some work from the Mac's graphics processor, so on battery you may prefer it off.
- Move the mouse over the picture to see the sound and capture buttons.

If the connection is lost, the app connects again by itself.

## Turn the PS5 on from the Mac

On the PS5 open **Settings → System → Power Saving → Features Available in Rest Mode** and turn on **Stay Connected to the Internet** and
**Enable Turning On PS5 from Network**. This works from rest mode only, not when the console is switched off completely.

## Play away from home

Next to the name of every account is a list. It says how ConsoleShift reaches the PS5:

| | Where you are | What it needs |
|---|---|---|
| **Local** | At home | Nothing more. Every account starts with it |
| **Online: PSN** | Anywhere with internet | One sign-in to PSN |
| **Online: Home Address** | Anywhere with internet | Open ports in your router at home, if you know how to set them up |

Begin with PSN. It needs nothing at home, and no port has to be open. When you are back home, choose **Local** again: it is quicker and needs no internet.

> Online is new. On the network at home the picture came through PSN from a real PS5, from another network it was not tried yet. So
> try it before you count on it: connect the Mac to the hotspot of a phone, and you are away from home for the PS5.

### Before you leave

1. Add the account at home and connect once.
2. Turn on both settings for rest mode on the PS5, see [above](#turn-the-ps5-on-from-the-mac), and leave the PS5 in rest mode or on. If it is
   switched off completely, nobody can turn it on from far away.
3. Choose **Online: PSN** and sign in, see below. ConsoleShift says which PS5 it has found.

### Online: PSN

Choose it in the list, and Sony's own sign-in page opens. Sign in with the account of this row, another one is refused. ConsoleShift does not read
or keep your password. If the page does not work there, or you sign in with a passkey, press **Use My Browser…** and follow the three steps.

Now press **Connect**. Sony's servers call the PS5 and turn it on from rest mode, that can take a minute. The picture then comes directly from your PS5 and
not through Sony. Whether the PS5 is on or not, ConsoleShift does not know before you connect, and the button that turns it on is not there: Connect
does that.

- PSN ends a sign-in from time to time. ConsoleShift then says so, and **Connect** opens Sony's page again.
- **Sign Out of PSN** in the same list deletes the key for PSN from the Mac.
- A VPN on the Mac often gets in the way. ConsoleShift says so if one is on: turn it off before you press **Connect**.
- [Typing on the PS5](controls.md#typing-on-the-ps5) from the Mac does not work over PSN yet. The PS5 shows its own keyboard.
- Some networks let no direct way through, for example in hotels and offices. Try another one, such as the hotspot of a phone.

### Online: Home Address

For this the router has to let the Mac in from outside:

1. In the settings of your router give the PS5 an address that does not change, and pass these ports on to it: **9295 (TCP)** and **9296, 9297 and 9302
   (UDP)**. Most routers call it port forwarding.
2. While you are at home choose **Home Address…** in the list, press **Find** and then **Save**.

Many providers change the address of a home from time to time. A name that follows it, from a DynDNS service, keeps working, and many routers offer one.
If your provider shares one address among several homes, this way does not work at all.

An open port can be seen by everybody on the internet, and the connection begins without encryption. So choose this way only if PSN does not work for
you.

### The picture

At 1080p the PS5 sends about 10 to 12 Mbit/s, and your internet at home has to send that much. If the picture stutters, choose 720p and a longer delay.

## Rest mode when you finish

Quit ConsoleShift or close its window while you are connected, and it asks about the PS5:

- **Leave It On:** only the connection ends.
- **Rest Mode:** the PS5 goes into rest mode, and ConsoleShift quits as soon as the PS5 has got the command. In rest mode the game stops for whoever is
  playing. If the PS5 cannot be reached, ConsoleShift stays open and says so.
- **Cancel:** you go on playing.

With **Do this every time** ticked your answer counts from then on, without a question. To change it, choose in **ConsoleShift → When You Finish
Playing**. When you go back to the accounts there is no question, because **Rest Mode…** is a button there. When you log out of the Mac or shut it
down there is none either: the PS5 stays on, unless you chose rest mode for every time.

## The menu bar icon

The controller in the macOS menu bar shows the state of the PS5: filled when it is on, an outline in rest mode, pale when the PS5 is not found, in
a circle while you watch. Click it to connect, turn the PS5 on, put it in rest mode or open the window.

When you close the window, the connection ends and the icon stays. To quit, choose **Quit ConsoleShift** in the icon's menu or press ⌘Q. If you do not need
the icon, turn off **ConsoleShift → Show in Menu Bar**. Then closing the window quits the app.

If the menu bar is full, macOS 27 hides some icons behind **«**. Click it to see them. To keep the ConsoleShift icon in sight, hold ⌘ and drag it towards
the clock.

## Screenshots and recordings

Everything is saved in **Movies → ConsoleShift**. One hour of 1080p takes about 5 to 8 GB. With Sharper Picture on, a screenshot is as large as the picture
on screen. Recordings and clips always stay as the PS5 sent them.

**The last moment.** ConsoleShift keeps the last 30 seconds in memory, and ⇧⌘R saves them. In **Capture → Keep in Memory** choose 15 or 30 seconds, one
or two minutes, or nothing. Two minutes take about 200 MB of memory and no extra work. A clip can be up to 10 seconds longer than you chose.

**Share.** After you save something, press **Share** in the corner, or ⇧⌘S later. A video goes out as a lighter copy: 720p that any phone and chat
can play, about 20 MB for 30 seconds. The original stays in Movies as it is. If your chat is not in the list, choose **Edit Extensions…** and
turn it on there, or choose **Copy** and paste the file into the chat.

## Remove everything

Delete the app and the folder `~/Library/Application Support/local.ps5-view`. On the PS5 remove the Mac in **Settings → System → Remote Play**.
