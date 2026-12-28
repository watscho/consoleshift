# Changelog

## 0.21.0

- **Ultra Low Latency**, the first choice in the Quality list, and **Ultra Low** in the list of delays. Every frame is shown as soon as the Mac has
  decoded it, and the sound no longer waits the 0.1 seconds that macOS keeps for it. If frames begin to come unevenly, ConsoleShift adds a few
  thousandths of a second, never more than 0.05, and takes them away again. It is made for a cable or very good Wi-Fi.
  [When to choose it](docs/controls.md#delay-while-playing). HDR works with it too, but macOS still shows that picture, a little later
- With Ultra Low the stick follows the mouse 250 times a second, twice as often as before
- The parts of ConsoleShift that receive the picture and send what you press go before other programs when the Mac is busy
- **View → Connection Details** shows how long decoding and drawing take, if ConsoleShift does it itself. **Round trip** is now measured all the time and
  not only while connecting. The connection report has three new columns at the end
- For the curious: a [way to compare](docs/benchmarks.md) ConsoleShift with other Remote Play apps on your own Mac, and a [roadmap](docs/roadmap.md)
- **Over PSN another picture no longer interrupts the game by itself.** The PS5 changes the picture only with a new connection, and through PSN that takes
  about a minute without picture and controller. So **Ultra Low Latency**, **Speed**, **Balanced**, **Quality** and the picture lists now change the delay
  at once and ask about the rest: **Reconnect Now** or **Later**
- After a game over PSN the app waits a few seconds before it calls the PS5 again. A call that came too early was not heard, and then half a minute went by

## 0.20.0

- **Play online, over the internet.** A list next to every account says how ConsoleShift reaches the PS5. Local is the home network, as before. **Online: PSN** plays from
  anywhere: you sign in once on Sony's own page, Sony calls the PS5, also out of rest mode, and the picture comes directly from it. **Online: Home
  Address** goes to the address of your home, if your router passes four ports on. [How to set it up](docs/getting-started.md#play-away-from-home).
  If a VPN gets in the way, the app says so. Typing on the PS5 from the Mac does not work over PSN yet
- **Reset Everything…** in the keyboard and mouse settings. All games get their ready-made keys back, and all settings for the keyboard, mouse and
  trackpad start over. It asks first, because your own profiles are deleted too
- **ConsoleShift → About ConsoleShift** says which version this is and when it was built. The bottom right corner of the account list says it too
- **Fill the Screen** is gone. It cut off the left and right edge of the picture, and with it the health bars and texts that many games have there. Full
  screen shows the whole picture again, on a MacBook with a black bar above and below
- The log no longer has addresses on the internet or anything that looks like a key

## 0.19.0

- **Rest mode when you finish playing.** Quit ConsoleShift or close its window while connected, and it asks whether to put the PS5 in rest mode too.
  The app quits when the PS5 has got the command. If it cannot be reached, the app stays open and says so. To stop the question, tick
  **Do this every time** or choose in **ConsoleShift → When You Finish Playing**. Going back to the accounts asks nothing, **Rest Mode…** is a button there

## 0.18.0

- **Fill the Screen** (⇧⌘F, in the View menu): full screen without black bars on a MacBook and other screens of 16:10. About 5% of the picture is cut
  off on the left and on the right. It is off until you switch it on. Screenshots and recordings keep the whole picture

## 0.17.0

- **The PS5's own vibration over Bluetooth, in full screen.** Until now that needed a USB cable, and without one ConsoleShift only told the two motors
  how strong to be. In full screen macOS turns on its Game Mode, and only then Bluetooth is quick enough for the vibration as the PS5 sends it. In a
  window everything stays as it was
- **Ready-made keys for 55 more games,** among them God of War, The Last of Us, Horizon, Ghost of Tsushima, Assassin's Creed, Resident Evil, Skyrim and
  Forza Horizon 5. They come from published lists and were not tried in the games. In the list they follow your own profiles, and ⌘1 to ⌘9 stay
  where they were. [All games](docs/controls.md#ready-made-profiles)

## 0.16.0

- **Vibration over a USB cable.** The PS5 sends vibration as a kind of sound. With a DualSense on a cable it now goes to the two handles as it is,
  and the triggers get their effects exactly as the PS5 sent them. Without a cable macOS only lets an app say how strong the motors are, so there it
  stays as it was. The cable can be plugged in and pulled out in the middle of a game
- Vibration comes together with the picture. Until now it ran ahead of it by about as much as the delay, over Bluetooth too
- For macOS a controller on a cable is also a speaker, and the volume set for it there makes the vibration weaker too. ConsoleShift says so and
  can turn it up
- If macOS moves its sound into a controller that was just plugged in, the game stays on the speakers or headphones it was on. To hear it from the
  controller, choose it in Sound → Output

## 0.15.0

- **Output** and **Input** in the Sound menu: the speakers or headphones for the game, and the microphone for the voice chat, only for ConsoleShift. If
  the chosen ones are disconnected, those of macOS take over, and when they come back, ConsoleShift returns to them
- **Hold a Key to Talk…** in the same menu: when you play with the keyboard and mouse, you are heard only while the key is down. No key does this until
  you choose one. It is the same in all games, and files with keys never hold it. The microphone stays open between two presses, so that the first
  word is not lost, but only silence goes out. It closes when the game gives the mouse back, and after five minutes without a press
- When the sound moves to other headphones or speakers, there is no long silence. macOS throws away what was waiting to be played, as much as the
  delay, up to 3 seconds, and ConsoleShift now hands it over again. This was measured with simulated devices
- If the sound output of macOS fails, ConsoleShift opens a new one. Until now the sound could stay away until the app was started again

## 0.14.0

- The mouse wheel and scrolling with two fingers can be put on any button, like a key: Scroll Up, Down, Left and Right. A notch is one press, and so
  is a swipe. In Minecraft the wheel goes along the hotbar. Z and X no longer do, 1 and 2 stay
- **While aiming** and **Up and down** in Keyboard and Mouse Settings: how quick the camera is while L2 is held, and in the vertical direction. Both
  start at 100%, so nothing changes until you touch them
- **Press once to hold**, for any button: one press holds it, the next one lets it go. For example, aiming on a trackpad without keeping two fingers
  down
- While you play with the keyboard, shortcuts of macOS without Command are off, for example Control with an arrow, which goes to another desktop.
  ⌘Tab, ⌘Space and screenshots stay on
- Touching Command by accident no longer stops you in the middle of a run, and a key you hold does not become a shortcut such as ⌘R. ⌘Q and ⌘L
  want a second press while the game has the mouse
- Fn can be a key
- The new settings go into files with keys. Versions 0.11.0 to 0.13.1 open such files without them, and older files work as they did

## 0.13.1

- When frames get lost or come late, ConsoleShift says on which side of the router the trouble is: the PS5's or the Mac's. The line at the top names
  the side and what helps there. Connection Details (⇧⌘I) has two new rows, Mac to router and Trouble, and the connection report four new columns at the
  end. For this the Mac sends your router a small echo request 50 times a second while you watch, and nothing leaves your home. If the router
  does not answer such requests, everything stays as it was
- The share of lost packets no longer jumps up when nothing was lost. It happened at the start of a connection and about every eleven minutes, and the
  PS5 was told about these losses too
- The mouse and the trackpad have their own speed and smallest move, and ConsoleShift sees by itself which one you use. ⌘= and ⌘- change the one you
  moved last. Both start at 100%, and a speed you had set before goes to both. Keyboard and Mouse Settings says what a tap and a click with two
  fingers do in the game, as set in macOS, and opens the trackpad settings of macOS
- The log no longer holds messages of the connection printed byte by byte. They were about a quarter of it

## 0.13.0

- **Speed**, **Balanced** and **Quality**: one choice for picture, frame rate, delay and Sharper Picture, on the first screen and in the Quality menu.
  What you have set yourself stays as it is and is called **Custom**, and you can come back to it. If the picture has to reconnect, the menu
  says so before you click, and it reconnects once
- **Auto** in the list of delays: the delay is as short as the network allows, from 0.05 to 0.3 seconds. It grows after several bad moments, not after
  one, and gets shorter by one frame at a time, at most every 30 seconds. It is off until you choose it, and a delay you choose yourself never
  changes by itself
- A delay of 0.05 seconds is really that short now. Until now the picture came as late as with 0.1. The sound cannot be that quick without
  breaking up, so with 0.05 it follows about 0.05 seconds after the picture
- Connection Details (⇧⌘I): a panel in the corner of the picture with the real delay, the delay this network needs, how evenly frames come, how much of
  the delay is left, lost packets and more. The short line of ⌘I stays as it was
- View → Save Connection Report… writes the same numbers as a table (CSV), one line for every second of the last hour of watching. It holds only
  numbers and is not sent anywhere
- **Quicker mouse** in Keyboard and Mouse Settings: with a mouse that sends 500 or more reports a second the camera follows a quick movement about
  0.01 seconds sooner and stops about 0.015 seconds sooner. Slow aiming stays as smooth as before. It is off until you tick it, separately
  for every game, and goes into a file with keys. The numbers were measured with simulated mice
- Two very quick clicks or key presses reach the game as two. They could melt into one, for example with a double tap on a trackpad
- A DualSense that drops out and comes back in the middle of a game gets its trigger effects and the colour of its light back at once. If the
  connection to the PS5 began without a DualSense, a short line says that the triggers need a new one
- ConsoleShift knows your PS5 from others by its number. In somebody else's home it no longer takes their PS5 for yours, sends it no wake-up
  signal and does not forget the address of your own. An account you added earlier learns the number the next time you connect
- The log has a new line every 5 seconds: the real delay from a frame's arrival to the screen, how evenly frames come, how long they wait, and how
  many packets are lost on the way, also those that were restored

## 0.11.0

- GTA VI: in a car the keys change to Driving by themselves, and back when you get out. ConsoleShift goes by the resistance the game gives to the
  triggers of the controller. T still switches by hand, and Keyboard → Driving Keys in a Car turns this off
- The delay is the same for watching and playing and changes only when you change it. **No Delay While Playing** is gone: it switched the delay off
  whenever you played, and over Wi-Fi the picture could stutter
- The delay starts at 0.15 seconds instead of 0.1: in a real game over Wi-Fi far fewer frames came late. A delay you have already chosen
  stays
- If the delay is longer than 0.15 seconds when you start to play, a short tip offers 0.15. It comes once per connection and goes by itself
- Connection hints are one short line at the very top now and cover less of the game. While you play they go after about 10 seconds.
  View → Connection Hints switches them off
- Mouse speed goes up to 1000%, it was 400%, and Smallest move up to 100%, it was 40%

## 0.10.0

- The app can be downloaded ready-made, as ConsoleShift.dmg on the Releases page. It is not signed with an Apple developer account, so macOS
  asks you to allow it the first time
- The app is now called ConsoleShift instead of L3R3. Accounts, keys and settings stay. Recordings go to Movies → ConsoleShift, older ones
  stay in Movies → L3R3. Files with keys end in `.consoleshiftkeys`, and `.l3r3keys` files still open
- Keyboard profiles for games: GTA VI (chosen at the start), GTA V, Red Dead Redemption 2, Cyberpunk 2077, The Witcher 3, Elden Ring,
  Marvel's Spider-Man 2, Hogwarts Legacy, Minecraft, EA SPORTS FC, and two for any game: Classic and No Mouse
- Your own profiles, each with its own keys and mouse settings
- Set All Keys in the keyboard window: the buttons are asked one after another and you only press the keys. Undo brings the old ones back
- Share your keys: a profile can be saved to a file, and such a file opens in ConsoleShift with a double click. It holds nothing about your accounts
- The keyboard has its own menu and its own line on the first screen. Keys changed in 0.9.0 become the profile My Keys
- Any delay from 0.05 to 3 seconds on a scale, on the first screen and in the View menu, next to the ready ones
- The delay is 0.1 seconds until you choose another one. It was 1 second
- Connection numbers over the picture (⌘I): frames and speed, lost and late frames
- An icon in the macOS menu bar shows whether the PS5 is on. Its menu connects, turns the PS5 on and puts it in rest mode. Closing the
  window now leaves the icon there. To quit, press ⌘Q. Without the icon (ConsoleShift → Show in Menu Bar) closing the window quits as before
- Type on the PS5 with the Mac's keyboard: when the console asks for text, a field appears over the picture. Use Controller (Esc) brings the
  PS5's own keyboard back. To switch it off, use Keyboard → Type Text on the PS5
- The Mac's microphone in the PS5's voice chat (⌘T), with a button over the picture. It is off at every start. On a real PS5 the
  level meter showed the voice and the button muted it
- Sharper Picture (⌘E): clearer letters and edges when the window is larger than the PS5's 1080p. Off until you turn it on
- The Share button and ⇧⌘S open the macOS share menu for the last screenshot, recording or clip. Videos go out as a lighter 720p copy
- Choose how much to keep in memory for ⇧⌘R: 15 or 30 seconds, one or two minutes, or nothing
- With several accounts the app reminds you to choose the one the game is running under
- The log tells whether buttons were sent to the PS5, but not which ones
- Fixed: with a VPN on, the Mac could not turn the PS5 on, and connecting or linking an account often failed. Turning on and connecting were tried on
  a real PS5, linking only with a stand-in

## 0.9.0

First public version.

- Watch a PS5 on the home network at up to 1080p HDR and 60 fps, with a delay from none to 3 seconds
- Several accounts, account ID lookup by nickname
- Console status, turning on and rest mode
- Play with a controller, including DualSense vibration, adaptive triggers, touchpad and motion
- Play with a keyboard and mouse, with a drawn editor for the keys
- Screenshots, recording, saving the last 30 seconds
- Mini window
- Hints when the connection loses frames or is late

Not yet tried in long real games: the keyboard and mouse, DualSense effects, and recording.
