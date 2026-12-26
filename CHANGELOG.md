# Changelog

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
  level meter showed the voice and the button muted it. A chat with other people has not been tried yet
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
