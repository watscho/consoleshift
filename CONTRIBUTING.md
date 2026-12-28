# Contributing

Bug reports, ideas and code are welcome.

## Report a problem

Write what you did, what you expected and what happened, with your macOS version, Mac model and how the PS5 is connected (cable or Wi-Fi). The
log helps: see [Reporting a problem](docs/troubleshooting.md#reporting-a-problem). Never attach `accounts.plist` or anything with `token` or `npsso`.

## Build it yourself

A Mac with Apple silicon and macOS 26 can build the app from the source with two commands. macOS does not block an app that was built on the same Mac.
It needs [Homebrew](https://brew.sh) and Apple's command line tools (`xcode-select --install` in Terminal).

1. Get the code: press the green **Code** button on GitHub, then **Download ZIP**, and open the downloaded file.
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

| What you see | What to do |
|---|---|
| `make: command not found` or a window about developer tools | Run `xcode-select --install`, wait until it finishes, try again |
| `Missing …/libcrypto.a` or `…/libopus.a` | Run `make setup` |
| `make setup` asks for Homebrew | Install it from <https://brew.sh>, then run `make setup` again |
| Homebrew is not in `/opt/homebrew` | `make BREW=/path/to/homebrew` |

If you give the app to someone, give them the source code too: `make package` puts both into one archive.

## Change the code

```bash
make setup
```

```bash
make run
```

```bash
make test
```

`make help` lists all commands. The tests take about two minutes and need no PS5. Windows appear by themselves while they run. The tests use their own
settings and accounts. A single test runs with `make test ONLY=recording`; the names are in `tests/run.sh`.
With `CONSOLESHIFT_QUIET=1` in front the windows stay invisible, which suits the tests that do not measure the picture, such as `home`.

GitHub builds every pull request and runs the tests too. Its Macs are virtual ones where the picture stutters, so a test that depends on time says `late` there
and not `FAIL`. Only a real Mac can tell about those.

Before you send a pull request:

1. `make` gives no warnings from `src/` and `make test` passes.
2. `make format` has been run.
3. Behaviour a user can see is described in `docs/` and in `CHANGELOG.md`.
4. If you touched `third_party/`, the change is in `third_party/patches/` and in [THIRD_PARTY.md](THIRD_PARTY.md), and `make verify` passes.
5. You say what you tried on a real PS5 and what you could not.

Start with [Architecture](docs/architecture.md). The rules for code and texts are in [AGENTS.md](AGENTS.md), they are the same for people.

By contributing you agree that your work is published under the project's licence, AGPL-3.0 with the OpenSSL exception.

## Add keys for a game

Add a row to `src/Input/Games.m`: the keys of the PC version on the default PS5 buttons of the same actions. The comment at the top explains how to
write them. Leave the ids of other games alone, they are saved in people's settings. `make test ONLY=keyboard` finds typing mistakes, keys used twice,
buttons without a key and labels that do not fit the drawing. In the pull request say where the keys come from and whether you tried them in the game.
