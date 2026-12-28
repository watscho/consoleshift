# How to compare ConsoleShift with chiaki-ng

There are no results here yet. A fair comparison needs one Mac, one PS5 and the same game for both apps, so it has to be made at home. This page says how.

## Before you start

- The same quality in both apps: 1080p, 60 fps, without HDR. In ConsoleShift choose **Ultra Low Latency**.
- The same window size, or full screen in both. The larger the picture, the more the graphics processor has to do.
- The same place in the same game. A quiet menu needs less than a race.
- Only one of the two apps at a time: the PS5 takes one at once. After closing one, wait ten seconds.
- For battery use, pull the power cable out, set the screen to a fixed brightness and close everything else.

## Processor, memory, graphics and battery

Connect, start the game and run this in the folder of ConsoleShift. It takes a minute:

```bash
make benchmark
```

Then do the same with the other app. Its name is the one in Activity Monitor, for chiaki-ng usually `chiaki`:

```bash
./scripts/benchmark.sh chiaki
```

Every run adds a line to `build/benchmark.csv`. Make at least three with each app, in turns, and compare the middle ones.

| Column | What it means |
|---|---|
| `cpu_pct` | The app itself. 100 is one core |
| `screen_cpu_pct`, `decoder_cpu_pct` | The parts of macOS that put the screen together and decode video. They work for whatever is open |
| `memory_mb` | Memory of the app |
| `energy_impact` | The number Activity Monitor calls Energy Impact |
| `gpu_pct_whole_mac` | How busy the graphics processor was, with everything that was open |
| `watts_whole_mac` | What the Mac took from its battery. Only without a power cable |

The script only watches an app that is already open. It connects to nothing and sends nothing.

## Delay

No program can measure the whole way from the PS5 to your eyes, because the PS5 does not say when it made a frame. A phone can:

1. Connect the PS5 to a TV or monitor and put the Mac next to it, so that both screens fit into the picture of the phone.
2. Film them in slow motion, 240 frames a second, while something sudden happens in the game: a menu opens, a shot is fired.
3. Count the frames of the film between the change on the TV and the same change on the Mac. Each one is 4.2 ms.
4. Do it at least ten times with each app and take the middle value.

The TV has a delay of its own, but it is the same for both apps, so the difference between them is right. Use the TV's game mode.

For the part inside the Mac, ConsoleShift has numbers of its own: ⇧⌘I shows Round trip, Jitter, lost packets, decoding, drawing and Real delay, and
**View → Save Connection Report…** saves them for every second.
