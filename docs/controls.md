# Controls

## Shortcuts

| Keys | What they do |
|---|---|
| ⌘F | Full screen |
| ⌘P | Mini window on top of other apps, and back |
| ⌘E | Sharper picture |
| ⌘I | Connection numbers in the corner of the picture |
| ⇧⌘I | Connection details: the real delay, the network and the buffer |
| ⌘S | Take a screenshot |
| ⌘R | Start or stop recording |
| ⇧⌘R | Save the last moment: 30 seconds, or as many as you choose |
| ⇧⌘S | Share the last screenshot, recording or clip |
| ⌘↑ ⌘↓ | Volume |
| ⇧⌘M | Mute |
| ⌘T | Microphone on or off, see also [Hold a key to talk](#hold-a-key-to-talk) |
| ⌘K | Play with the keyboard and mouse, and stop |
| ⌘, | Keyboard and mouse settings |
| ⌘1 to ⌘9 | Keys for another game |
| ⌘= ⌘- | Mouse or trackpad faster or slower, the one you moved last |
| ⇧⌘H | The PS button |
| ⌘N | Add an account |
| ⌘L | Back to the account list. While you play with the keyboard, press it twice |
| ⌘Q | Quit, also twice while you play with the keyboard. Then a question about [rest mode](getting-started.md#rest-mode-when-you-finish). Closing the window leaves the menu bar icon |

Connect with the account that the game is running under. The PS5 passes your keys and buttons on in the name of the account chosen in ConsoleShift, and a
game started by another account does not react to them.

## Controller

1. On the DualSense hold **Create** and **PS** until the light blinks fast. On the Mac open **System Settings → Bluetooth** and connect it.
2. Press **Connect** in ConsoleShift. Connect the controller first: then the PS5 also sends vibration and adaptive triggers.
3. Choose a short delay, see [Delay while playing](#delay-while-playing).

The controller plays while the ConsoleShift window is in front or the mini window is open. To give it back to the console, connect it to the PS5
with a cable and press PS. Other controllers that macOS supports work too, without the DualSense effects.

If the DualSense drops out while you play, turn it on again. Its trigger effects come back by themselves.

**With a USB cable or in full screen the vibration is finer.** The PS5 sends vibration as a kind of sound. A DualSense gets it as it is over a USB
cable, and over Bluetooth while the game fills the screen: then macOS turns on its Game Mode, and Bluetooth becomes twice as quick. In a window over
Bluetooth ConsoleShift only tells the motors how strong to be. You can plug the cable in or leave full screen during a game, the game goes on. The
line under Controller → Vibration and Adaptive Triggers says which way the vibration goes.

Over Bluetooth it needs a delay of at least 0.1 seconds, with a shorter one the vibration comes a little after the picture. With two DualSense
controllers on Bluetooth at once it stays off: disconnect the other one. If you turn Game Mode off in the menu bar, it stays off too.

The sound of the game stays on your speakers or headphones. To hear it from the controller, choose it in **Sound → Output**.

If macOS keeps the PS button for itself, press ⇧⌘H.

## Delay while playing

The shorter the delay, the sooner the game answers and the better it plays. But a short delay also leaves less time for frames that come late, so
it needs a fast and steady network. If your delay is longer than 0.15 seconds when you start to play, a short line at the top offers
0.15. It goes away by itself after 5 seconds.

- Start with 0.15 seconds, the default, which is also what **Balanced** and **Quality** use. **Speed** sets 0.05. If the picture stutters, try 0.2
  on the scale in the View menu. On a steady network try 0.1.
- **Auto**, in the list of delays, looks for the shortest one by itself, from 0.05 to 0.3 seconds. When several moments in a row were bad, it gets
  longer at once. When the network is calm, it gets shorter by one frame every 30 seconds, so give it a few minutes. Each such
  step holds the picture for about three frames. Choose a delay or touch the scale to switch Auto off.
- 0.05, the shortest on the scale, is for a cable. Pauses in the network longer than that show as stutter, and the sound follows about
  0.05 seconds after the picture.
- **Ultra Low**, also in that list, is for games where every moment counts, with a cable or very good Wi-Fi. Frames are shown as soon as they are
  there, and the sound comes as soon as your speakers allow. When frames come unevenly, the delay grows to as much as 0.05 seconds and later goes back.
  Longer pauses show as stutter: then choose Auto. Bluetooth headphones add 0.1 to 0.3 seconds to the sound, no app can change that.
- Connect the PS5 to the router with a cable, and the Mac too if you can. With Wi-Fi, use the 5 GHz network and stay close to the router.

The delay is the same for watching and playing. If the network gets worse, a line at the top offers a longer delay or a lower quality, and says
whether the trouble is [on the PS5's or on the Mac's side](troubleshooting.md). With Auto it offers a longer delay only when 0.3 seconds are not enough. While you
play, press ⌘↩ to accept it, or wait and it goes away. To switch these lines off, take the tick off **View → Connection Hints**.

## Keyboard and mouse

Press **⌘K** while watching. The cursor hides and the mouse or the trackpad becomes the right stick. If you switch to another app, the cursor comes
back. Click the picture to give the mouse to the game again. Press ⌘K once more to stop.

While the game has the mouse, the shortcuts of macOS that work without Command are off, in every app. Otherwise Control with an arrow would take
you to another desktop. Those with Command work as always: ⌘Tab, ⌘Space, screenshots. If your thumb touches Command by accident, you keep
running.

Choose your game next to **Keyboard** on the first screen, or in **Keyboard → Game** (⌘1 to ⌘9) while you play. The controller and the settings
of the game stay as they are: ConsoleShift puts the keys of the PC version on the default PS5 buttons of the same actions.

**GTA VI** is chosen at the start. Its keys are those of GTA V on a computer. There are two layouts: On Foot and
Driving. In a car ConsoleShift switches to Driving by itself, and the corner shows which one is on. **T** switches them by hand:

| | On Foot | Driving |
|---|---|---|
| W A S D | Move | Gas, brake, steer |
| Mouse | Look | Look |
| Left button | Shoot (R2) | Shoot (R1) |
| Right button | Aim (L2), also left Option | Shoot (R1) |
| Left Shift | Run (L3) | Lean forward on a motorcycle |
| Left Control | Crouch (○) | Lean back on a motorcycle |
| Space | Jump (✕) | Handbrake (✕) |
| F | Interact (△), also E | Get out (△) |
| Q | Cover (R1) | Indicate left, hold for the vehicle menu (D-pad left) |
| E | Interact (△) | Horn (L3) |
| R | Hit (□) | Hit (□) |
| H | | Headlights (○), also X. Hold to duck |
| Tab | Holster, hold for weapons (L1) | The same |
| C | Look behind (R3) | The same |
| Z | Walk slowly | |
| Arrows | D-pad, up is the phone | The same |
| Middle button | Phone (D-pad up) | The same |
| V, M | Map (touchpad) | The same |
| Esc, P | Options | The same |
| B | Create | The same |
| Return, Backspace | ✕ and ○ in menus | ✕ in menus |
| **T** | **Switch to Driving** | **Switch to On Foot** |

ConsoleShift knows that you are in a car by the resistance that GTA VI gives to the triggers of the controller. You do not need a controller for
this. It worked in a car, on a jet ski, on a scooter and on a moped on one PS5, other vehicles may not be noticed. A moped whose engine is already
running gives no sign until it gets gas. If W does not move it, press **T**: your choice stays until you get in or out again.

The keys go back to On Foot when you get out with **F**. If you were thrown off, hold **W** for two seconds or press **T**. To switch by hand
only, take the tick off **Keyboard → Driving Keys in a Car**. In the other games with two layouts use **T**.

### Ready-made profiles

| Game | Worth knowing |
|---|---|
| GTA VI | See above. For the default controls of the game, not for its Classic scheme |
| GTA V | Two layouts. Space is the handbrake, E the horn, H the lights, X ducks, Tab changes the weapon in a car |
| Red Dead Redemption 2 | Q also slows the horse down. Dead Eye is the middle button while aiming |
| Cyberpunk 2077 | Two layouts. Left Option is the weapon wheel, Tab the scanner, middle button or E the grenade |
| The Witcher 3 | V is the strong attack, on a computer it is Shift + click |
| Elden Ring | Shift is the strong attack and Control the skill, on a computer they are Shift + click |
| Marvel's Spider-Man 2 | Shift swings and runs, T parries, E shoots webs, 1 heals |
| Hogwarts Legacy | Hold the left button and press 1 to 4 for spells. The ancient magic finisher is Tab and Z together |
| Minecraft | The mouse wheel goes along the hotbar, or 1 and 2 |
| EA SPORTS FC | Arrows run, W A S D are the four buttons, E sprints, I J K L are the right stick |
| Classic | Arrows are the D-pad, W △, A □, S ✕, D ○, Q L1, E R1, Z L2, C R2. I J K L are the left stick |
| No Mouse | W A S D move, arrows look, J K L I are □ ✕ ○ △ |

Below them in the list are more games, by name:

| Game | Worth knowing |
|---|---|
| Alan Wake 2 | E is the flashlight, the middle button or Q makes it brighter. Tab and M both press the touchpad |
| Assassin's Creed Mirage | Hold the left button for a heavy attack. G throws a tool while you aim |
| Assassin's Creed Shadows | G is the heavy attack and shoots, on a computer the heavy attack is Shift + click |
| Assassin's Creed Valhalla | R is the heavy attack and shoots the bow. The raven is on ↑ |
| Atomic Heart | Hold Q and press E for the second skill. Press F twice and hold it to scan |
| Batman: Arkham Knight | Two layouts, On Foot and Batmobile. Left Option aims a gadget and Control fires it. For tank fights press T and hold Option: Control is the cannon, F the gun |
| Black Myth: Wukong | Hold E and press a mouse button, Control or Space for spells. For the game's own controls of Type A |
| Borderlands 3 | Two layouts. E and R are the same button |
| Borderlands 4 | Two layouts. H heals, because T switches the layout. Hold Z to ping |
| Clair Obscur: Expedition 33 | In a battle F parries, Q dodges, E is for skills, R for items, C skips the turn |
| Control | Hold F to interact, tap it to change the weapon |
| Dark Souls III | Shift is the strong attack, on a computer it is Shift + click. X jumps while you run |
| Days Gone | Two layouts. Tab rolls and H is the flashlight. The map is a swipe on the touchpad, which needs a controller |
| Dead Island 2 | Option and Q together are the special attack, Shift and E together Fury |
| Dead Space | The left button stomps, Space hits |
| Death Stranding | Two layouts. The right button leans to the left, the left one to the right |
| DOOM Eternal | Hold Q for the weapon wheel, tap it for the last weapon |
| Dying Light 2 | Hold H to heal. Both mouse buttons together kick. X looks back |
| F1 25 | F is DRS and the pit limiter, Space and Shift change gears, R looks back |
| Fallout 4 | Hold Option for a grenade. Hold V to build in a settlement |
| Far Cry 6 | Two layouts. Hold E to interact and Z to heal. Control opens the parachute |
| Forza Horizon 5 | Space is the handbrake, R rewinds, Q is □, which activates things |
| Ghost of Tsushima | The bow shoots with E, not with a click. The Guiding Wind is a swipe on the touchpad, which needs a controller |
| God of War | Aim with Control: the right button is the heavy attack, as on a computer |
| God of War Ragnarök | The same. Hold Q and press 3 to turn around |
| Helldivers 2 | Two layouts. Hold Control and enter the codes with the arrows, not with W A S D |
| Horizon Forbidden West | The middle button or T is the light attack. The left button shoots and is the heavy one |
| Horizon Zero Dawn | R or the middle button is the light attack. The left button shoots and is the heavy one |
| Indiana Jones and the Great Circle | F is the whip, V blocks, R pushes |
| It Takes Two | V runs, on a computer it is Caps Lock |
| Kingdom Come: Deliverance II | Hold I for the torch and M for the visor |
| Lies of P | Q jumps while you run, on a computer it is Space |
| Mafia: Definitive Edition | Two layouts. Hold E to get in and out. L is the speed limiter, H the horn |
| Marvel's Spider-Man, Miles Morales | Shift swings and runs. Shift and the right button together zip to a point. As Miles hold Q for venom |
| Metro Exodus | Hold Z, then E is the backpack, 1 the binoculars, Space the lighter, Control the night vision |
| Monster Hunter Wilds | Two layouts, Melee and Bow and Bowgun. In Melee hold Option for the Focus Mode |
| Need for Speed Unbound | Shift is the nitro, Space the handbrake, O and L change gears |
| No Man's Sky | Two layouts, On Foot and Ship. In the ship the arrows steer and the mouse only looks around |
| Ratchet & Clank: Rift Apart | Hold E for the weapon wheel |
| Resident Evil 4 | Hold S and press Q to turn around |
| Resident Evil Village | The same |
| Returnal | The game tells half a press of L2 from a full one, and a mouse button is always a full one. So the right button is likely to be the second fire and not the aim |
| Rocket League | W and S are the pedals, E and Q tilt the car in the air |
| S.T.A.L.K.E.R. 2 | Hold Tab, then R changes the ammunition and H the fire mode |
| Sekiro | Both mouse buttons together are the combat art |
| Skyrim | Option runs and Shift walks. Tab opens the map, items and magic |
| Split Fiction | Control and Q are the same button: down and cancel |
| Star Wars Jedi: Survivor | 3 is the cable, on a computer it is E |
| Star Wars Outlaws | Two layouts, On Foot and Speeder. In the ship use On Foot. Hold R to reload |
| Stellar Blade | Hold Control and press F to shoot. Hold E or Option with an attack for skills |
| Terraria | Esc opens the inventory, P pauses the game |
| The Crew Motorfest | Shift is the nitro, Space the handbrake, R rewinds |
| The Last of Us Part I | Hold Q to listen. While you aim, R shoots too |
| The Last of Us Part II | Tap Shift to dodge, hold it to run |
| Uncharted: Legacy of Thieves | Two layouts. The game has no button to run. Shift rolls and takes cover |

To see all keys of a profile, open its drawing: **⌘,**.

The keys come from published lists for the PC and PS5 versions and have not been tried in every game, those of the second table in none. For
Borderlands 4, Dead Space, Forza Horizon 5, Horizon Forbidden West, Kingdom Come: Deliverance II, Monster Hunter Wilds and The Crew Motorfest we
found few lists or only those of another version, so expect a wrong key there sooner. If one is wrong, change it, and tell us.

A key can press the touchpad, but not swipe on it or choose its left or right half. Where a game asks for that, use a controller.

Some online games treat a keyboard that acts as a controller as cheating, so there are no ready-made keys for competitive shooters. Check the rules
of the game before you use this in matches against others.

### Change the keys

Open **Keyboard → Keyboard and Mouse Settings…** (⌘,), or press **Set Keys…** on the first screen. You do not have to be connected to the PS5.

1. Choose the game at the top, and the layout if it has two.
2. Click a button on the drawn controller. It turns orange.
3. Press a key or the right mouse button, or scroll. To choose the left mouse button, click the same place again.
4. Under the drawing you can add a second key or leave the button empty.

Press any key to see what it does: its button lights up. **Reset This Layout** brings back the ready-made keys.

**Reset Everything…** puts all games and all settings for the keyboard, mouse and trackpad back to how they were on the first start. The key for
talking goes too, and so do your own profiles. It asks first, because this cannot be undone. To keep a profile, choose **Save to File…** under **…**
before. The game you chose stays chosen, and accounts, quality, delay and sound do not change.

**Press once to hold**, next to the keys of a button, saves your fingers: one press holds the button, the next one lets it go. With it on L2 you
click once to aim and once more to stop, which helps most on a trackpad. Such buttons have a blue frame. When the mouse leaves the game or the
layout changes, all of them are let go.

**Fn** can be a key too. If macOS opens something when you press it, for example emoji, choose **Do Nothing** next to **Press 🌐 key to** in **System
Settings → Keyboard**. Caps Lock cannot be a key, because macOS does not tell when it is let go. The side buttons of a mouse are called **Mouse 4**
and **Mouse 5**. Fn and the side buttons were not tried on real ones yet.

To set the whole layout at once, press **Set All Keys**. The buttons turn orange one after another, and you only press the keys:

- To choose the left mouse button, click the orange button. Any other button you click is asked next.
- **Keep W** (or **Skip**, if there is no key) leaves the button as it is. **Leave Empty** takes its keys away.
- If the key already belongs to a button you have passed, ConsoleShift asks you to press it again before it moves the key.
- **Back** returns to the previous button. **Stop** ends early and keeps what you have set so far.
- **Undo** at the end brings back all keys as they were before.

Second keys stay as they are. The right stick is asked for only where it has keys already, because the mouse does its work.

The **…** button next to the game makes a profile of your own from the one you see, renames it or deletes it. Every profile keeps its own keys,
mouse and trackpad settings.

### Mouse and trackpad

Under the drawing the mouse and the trackpad have a row each, with their own **Speed** and **Smallest move**. ConsoleShift sees by itself which of the
two you move and uses its settings. Its name in the window is blue. Both speeds start at 100%. If you had changed the speed before version
0.13.1, both begin with that speed.

The third row and the keys are the same for both:

- **While aiming** is the part of the speed that is left while L2 is held. At 50% you aim twice as slowly. In a car it changes nothing, because L2 is
  the brake there.
- **Up and down** is the speed in this direction, compared with the one to the sides.
- **Invert up and down** turns this direction around.

The trackpad works in the game as you have set it in macOS:

| In System Settings → Trackpad | In the game |
|---|---|
| Tracking speed | Counts together with **Speed** in ConsoleShift |
| Tap to click | A tap is the left button. If shots go off by accident, turn it off |
| Secondary click | The right button, for example with two fingers |

**Trackpad in macOS…** opens these settings. They apply to the whole Mac, not only to the game. Swipes with three or four fingers stay with macOS.
If they take you out of the game, turn them off there under **More Gestures**.

A Magic Mouse has a surface for fingers too and may count as a trackpad. This was not tried. Move it and look which name turns blue.

### Scrolling

The mouse wheel, or two fingers on the trackpad, are four more keys: **Scroll Up**, **Scroll Down**, **Scroll Left** and **Scroll Right**. Put them on
any button like a key. One notch of the wheel is one press, and so is one swipe. If you keep sliding, more presses follow, up to five a second. Up is
away from you, whatever **Natural scrolling** is set to in macOS.

In Minecraft the wheel goes along the hotbar. These profiles use it too, mostly to change weapons or items: Atomic Heart, Borderlands 3 and 4,
Dark Souls III, Days Gone, Dead Island 2, Far Cry 6, S.T.A.L.K.E.R. 2, Star Wars Outlaws, Terraria and both parts of The Last of Us.

### Share your keys

1. In the keyboard window choose the profile, press **…** and then **Save to File…**.
2. Send the file to a friend, for example in a messenger. It holds only the keys, the mouse and trackpad settings and the name of the profile,
   nothing about your accounts or your PS5.
3. Your friend opens the file with a double click, or with **…** → **Open from File…**, and presses **Add**.

The keys become a new profile, so nothing your friend has is replaced. Both of you need a version of ConsoleShift that has these commands. Before
0.14.0 it does not know scrolling, **Press once to hold**, **While aiming** and **Up and down**, and opens the rest.

### If aiming feels wrong

- Change the speed while playing: ⌘= and ⌘-. It is the speed of the one you moved last, the mouse or the trackpad. It starts at 100% and goes up to
  1000%. A trackpad may need more than a mouse.
- If only aiming with L2 is too quick or too slow, change **While aiming** in the same window. If the camera goes slower up and down than to the
  sides, raise **Up and down**.
- If the game ignores small movements, raise **Smallest move** in the same window, but only until the game reacts. At 100% every movement
  turns the camera at full speed, and exact aiming is impossible.
- If the camera goes on a little after you stop the mouse, tick **Quicker mouse** in the same window. It is made for mice that send 500 or more
  reports a second, as most gaming mice do. With a mouse of 125 reports nothing changes. If the camera shakes with it, take the tick off.
- With a mouse, macOS makes quick movements go further than slow ones. To switch this off, open **System Settings → Mouse → Advanced…** and turn off
  **Pointer acceleration**. It was not tried with ConsoleShift yet.
- In the game raise the camera sensitivity and lower the stick dead zone, if it has these settings.

For the PS5 this is an ordinary controller, so the camera turns no faster than with a stick and aiming is not as exact as on a computer.

## Typing on the PS5

When the PS5 asks for text, for example in its search, a field appears over the picture. Type or paste the text there, in any language: it shows up
on the PS5 at once. While the field is open, the PS5 hides its own keyboard. With **Online: PSN** this does not work yet: there the PS5 shows its own.

- **Done** or Return finishes.
- **Use Controller** or Esc gives you the PS5's keyboard with the text typed so far. This is also the way to cancel: press ○ after that.

If you play with the keyboard and mouse, they work in the field first and return to the game when you finish.

The field shows passwords as you type them. The text goes only to your PS5 and never gets into the log.

To switch this off, use **Keyboard → Type Text on the PS5**.

## Voice chat

With **⌘T** or the microphone button over the picture you talk in the PS5's voice chat, in a party or in a game, through the Mac's microphone.
The first time macOS asks whether ConsoleShift may use it. Join the chat on the PS5 as usual.

- A blue microphone means that you can be heard, a crossed-out one that the microphone is off. While it is on, macOS also shows its orange dot.
- It is always off when you start watching, and goes off when you go back to the account list. After a short break in the connection the talk goes
  on, after 20 seconds without the PS5 the microphone goes off.
- ConsoleShift uses the microphone that is chosen in macOS, or another one from **Sound → Input**. You can change it while you talk.
- macOS takes the noise and the sound of the game from the speakers out of your voice. If your friends still hear the game, use headphones.
- To see how loud you are, open **Settings → Sound → Microphone → Adjust Microphone Level** on the PS5 with the microphone on, and talk.
- With AirPods the game can sound worse while the microphone is on, because Bluetooth then carries both directions. Choosing the Mac's own
  microphone in **Sound → Input** helps. With a key to talk this is so between two presses too, because the microphone stays open.
- Screenshots, recordings and saved moments never contain your voice.

### Hold a key to talk

If you play with the keyboard and mouse, a key can open the microphone. You are heard only while it is down.

1. Choose **Sound → Hold a Key to Talk…**. In the drawing **Talk in Voice Chat** turns orange.
2. Press the key you want. Until you choose one, no key does this. N is free in all ready-made profiles.
3. While you play, hold the key and talk. The corner of the picture says **Microphone on**.

The first press has to open the microphone, which takes a moment, so wait for **Microphone on**. After that the key works at once: the microphone stays
open between two presses, with the orange dot of macOS, but only silence goes out. It closes when the game gives the mouse back, for example with
⌘K or ⌘Tab, and after five minutes without a press.

- Your voice goes on for 0.2 seconds after you let the key go, so the end of a word is not cut off.
- With **Press once to hold** one press turns your voice on and the next one off.
- The key is the same in all games, unless it does something else there. **Reset This Layout** leaves it alone, **Leave Empty** takes it away.
- Files with keys never hold it, so a file from a friend cannot open your microphone.
- With the microphone on by ⌘T you are heard all the time, and the key changes nothing.

## Speakers and headphones

**Sound → Output** chooses where the game plays, only for ConsoleShift: for example the game in the headphones and the rest of the Mac on the
speakers. **System Setting** plays where macOS does.

If the chosen headphones or the chosen microphone are disconnected, those of macOS take over. When yours are connected again, ConsoleShift goes back
to them by itself. Each time the corner of the picture says where the sound goes now.
