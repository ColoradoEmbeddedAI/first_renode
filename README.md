# first_renode

Renode-based emulation and testing of the STM32F407VG blink+UART firmware from
[`../first_embedded`](../first_embedded) (the full "Part 3" variant: LED blink + UART TX +
UART RX command handling). This project starts from the assumption that a built `firmware.elf`
already exists (`build/firmware.elf`, copied from `first_embedded`'s `uart-rxtx` build) — there
is no source code or Makefile here, only Renode assets that load and drive that ELF.

## Installation

Renode supports both Linux and macOS. Follow the subsection for your OS below — each one lands
Renode in `~/renode_portable`, the path every command in this README assumes — then do the shared
[Robot Framework prerequisites](#robot-framework-prerequisites).

### Linux

Follow the "Using the Linux portable release" instructions from
[Renode's own installation guide](https://github.com/renode/renode#installation), grabbing a
**stable, numbered release** (this project assumes v1.16.1, matching what's referenced throughout
this README) from the [Releases page](https://github.com/renode/renode/releases) instead of the
guide's nightly-build example. Extract it into `~/renode_portable`:

```
mkdir ~/renode_portable
wget https://github.com/renode/renode/releases/download/v1.16.1/renode-1.16.1.linux-portable.tar.gz
tar xf renode-1.16.1.linux-portable.tar.gz -C ~/renode_portable --strip-components=1
```

You do still need to install the guide's other dependencies — the portable package embeds its own
dotnet runtime (confirmed here: `renode --version` reports `runtime: .NET 8.0.12` even though this
machine has no system-wide `dotnet` command), but the GTK/X11 packages under "Other dependencies
(Linux only)" are separate from that and the guide only gives an install command for **Ubuntu
20.04**, not the 24.04 this machine actually runs. Two of the listed packages don't resolve as-is
on 24.04:

- `libgtk2.0-0` → renamed `libgtk2.0-0t64` (24.04's 64-bit `time_t` transition)
- `gtk-sharp2` → not packaged at all on 24.04 (only `gtk-sharp3` is available)

In practice, every workflow in this README runs with `--console`/`--disable-xwt` (no GUI window),
and none of the GTK-dependent packages (`libgtk2.0-0`/`gtk-sharp2`/`screen`/`uml-utilities`) are
actually installed on this machine — everything above still worked. Treat them as needed only if
you want the GUI Monitor window; if you're staying console-only, you likely don't need to chase
down the 24.04 equivalents at all.

### macOS

Renode ships the Mac build as a `Renode.app` bundle inside a `.dmg` rather than a flat tarball, so
there's one extra unwrap step — but the bundle is relocatable and self-contained, and
`~/renode_portable` still works as the install target.

Grab the **portable, dotnet-bundled** dmg from the same
[Releases page](https://github.com/renode/renode/releases) (v1.16.1, to match the rest of this
README). Only **Apple Silicon** has a v1.16.1 portable build — Intel Macs, see the note at the end
of this section:

```
mkdir ~/renode_portable
cd ~/renode_portable
curl -LO https://github.com/renode/renode/releases/download/v1.16.1/renode-1.16.1-dotnet.osx-arm64-portable.dmg
hdiutil attach renode-1.16.1-dotnet.osx-arm64-portable.dmg      # mounts at /Volumes/Renode_1.16.1 (path is echoed)
cp -R "/Volumes/Renode_1.16.1/Renode.app" ~/renode_portable/
hdiutil detach "/Volumes/Renode_1.16.1"
chmod -R u+w ~/renode_portable/Renode.app                       # cp -R kept the dmg's read-only mode
xattr -dr com.apple.quarantine ~/renode_portable/Renode.app     # clear Gatekeeper quarantine
```

(If you skip the `chmod`, `xattr` fails with `Permission denied` on the bundled `.dylib`s.)

The bundle keeps `renode` and `renode-test` under `Renode.app/Contents/MacOS/`. Put that directory
on your `PATH` so every bare `renode` / `renode-test` command in the rest of this README works
exactly as written for Linux:

```
echo 'export PATH="$HOME/renode_portable/Renode.app/Contents/MacOS:$PATH"' >> ~/.zshrc
exec zsh
```

`renode` is a self-contained binary carrying its own bundled .NET runtime — like the Linux
portable release, there's no system-wide `dotnet` to install. Confirm with:

```
renode --version
```

**GUI dependencies:** none. Every workflow in this README runs `--console`/`--disable-xwt` (no GUI
window), so you don't need XQuartz or any GTK packages — same console-only story as the Linux
notes above.

**Command-line tools:** the `python3` used for the venv below (and `git`) come from
`xcode-select --install` if you don't already have them.

**Intel Macs:** v1.16.1 has no `osx-x64` portable build. Either `brew install renode/tap/renode`
(installs into a Homebrew-managed prefix, not `~/renode_portable`, and tracks whatever version the
formula pins) or download a nightly `renode-latest.osx-x64-portable.dmg` from
[builds.renode.io](https://builds.renode.io) and accept a version skew from the v1.16.1 this
README assumes.

### Robot Framework prerequisites

The guide's [Additional Prerequisites](https://github.com/renode/renode#additional-prerequisites)
section says to `pip install` Robot Framework's dependencies directly. Do that inside a virtual
environment instead of on the host Python — created once, from inside `~/renode_portable`. The
guide points at Renode's `tests/requirements.txt`, but the only two packages that file pulls in
that `renode-test` and the tests here actually need are `robotframework` and `psutil`:

```
cd ~/renode_portable
python3 -m venv renode-venv
source renode-venv/bin/activate
python3 -m pip install robotframework psutil
```

This is the `renode-venv` referenced throughout this README (e.g. Phase 4's `PATH=
"~/renode_portable/renode-venv/bin:$PATH"` prefix) — reactivate it (or just prepend its `bin/` to
`PATH`) in any new shell before running `renode-test`.

## No board? Start here.

Every workflow below runs entirely in [Renode](https://renode.io/) (already installed at
`~/renode_portable/`, v1.16.1.4678) — **no physical STM32F4Discovery board, no ST-LINK, no
OpenOCD required.** If you don't have the board, this is your complete substitute development
loop: build → run → observe → debug → automated-test, all in emulation.

| Phase | What you do | Hardware-equivalent step it replaces |
|-------|-------------|----------------------------------------|
| 1a | Boot the firmware, watch the LED blink as console log lines | Flashing the board and watching the onboard LED |
| 1b | Connect to the emulated UART over TCP, send/receive commands | Plugging in a USB-UART adapter and opening a serial terminal |
| 2  | Run one script that does both 1a and 1b automatically | The same thing, scripted |
| 3  | Attach GDB to the emulator and debug | OpenOCD + ST-LINK + GDB debugging |
| 4  | Run automated Robot Framework tests | A regression check you'd otherwise have to do by hand |

**In a hurry to debug something?** Jump straight to [Phase 3](#phase-3--gdb-debugging) — it
doesn't require reading 1a/1b/2 first.

## Firmware reference

- LED: PD12 (green, active-high) via GPIOD.
- UART: USART2, PA2=TX / PA3=RX, 115200 8N1, fully polled.
- Boot banner: `=== STM32F4DISCOVERY blink demo ===`, followed by usage hints and a `> ` prompt.
- Default blink: 2000 ms period (0.5 Hz) — prints `blink: LED ON   period=2000 ms` /
  `blink: LED OFF  period=2000 ms` on every toggle.
- RX command: `rate <ms>` (200–20000 valid) changes the blink period; replies
  `OK: period=<val> ms` or `ERR: ...` for bad input.

## The platform file

[`platforms/stm32f4_discovery_full.repl`](platforms/stm32f4_discovery_full.repl) starts from
Renode's stock `platforms/boards/stm32f4_discovery.repl` (which already has the LED wired to
GPIOD pin 12, matching this firmware) and adds two fixes:

1. **SysTick frequency.** The stock board uses `systickFrequency: 72000000`, but this firmware
   assumes an undivided 16 MHz HSI SysTick clock (reload=15999 for a 1 ms tick). Left unfixed,
   the emulated blink runs about 4.5x too fast. The override sets it to `16000000`, which makes
   blink toggles land at exactly 1.000s, 2.000s, ... of virtual time.
2. **CCM RAM.** The real STM32F407 has 64KB of CPU-only CCM RAM at `0x10000000`, entirely
   missing from Renode's stock platform. Added as an extra memory region for completeness (this
   firmware doesn't use it, but a platform description claiming to model this chip should have
   it).
3. **SRAM/flash sizes.** The stock board models `sram` as 256KB and `flash` as 2MB (likely copied
   from a bigger STM32F4 variant), versus the real STM32F407VG's 128KB of contiguous main SRAM
   (112KB SRAM1 + 16KB SRAM2) and 1MB of flash. This firmware never probes memory size, so the
   discrepancy was harmless either way, but the sizes are corrected here to keep the platform
   description accurate for reuse in future projects.

Every command sequence below references this file.

## Phase 1a — Watch it boot, console only, no UART

The goal: see the LED blink as plain console output, with zero UART involved. Renode's LED
peripheral doesn't log by default — enabling NOISY-level logging on it does:

```
$ renode --console
(monitor) mach create
(machine-0) machine LoadPlatformDescription @platforms/stm32f4_discovery_full.repl
(machine-0) logLevel -1 sysbus.gpioPortD.UserLED
(machine-0) sysbus LoadELF @build/firmware.elf
(machine-0) start
```

After `start`, you'll see lines like this scroll by, roughly once per second:

```
16:32:36.7150 [NOISY] gpioPortD.UserLED: LED state changed to True
16:32:49.5598 [NOISY] gpioPortD.UserLED: LED state changed to False
```

(Note: the command path is `sysbus.gpioPortD.UserLED`, but the printed log line uses the shorter
`gpioPortD.UserLED` — same object, just Renode's internal display name.)

This is the scripted-by-hand equivalent of flashing the board and watching the LED — except
you're watching Renode announce every state change in the console.

**Gotcha:** don't run `emulation RunFor "N"` after `start` — it errors with "not available when
emulation is already started." `start` runs freely in real time; `RunFor` is for the
time-bounded scripted runs used later in Phase 4's tests.

**Gotcha:** the `HH:MM:SS.ffff` prefix on each log line is host wall-clock time, not emulated
time — `start` doesn't run in lockstep with real time, so don't expect the gaps between LED
toggle lines to equal the firmware's 2000ms period. To check actual elapsed emulated time, type
`emulation GetTimeSourceInfo` into the console at any point (even mid-scroll, while log lines are
still streaming) — it prints `Elapsed Virtual Time` alongside `Elapsed Host Time`.

**Gotcha:** Ctrl+C does not cleanly pause the emulation. To stop, type directly into the same
console — the Monitor reads stdin concurrently with printing logs, so you don't need a quiet
prompt first — `pause` halts the CPU (resume later with `start`), or `quit` exits Renode
entirely.

## Phase 1b — UART over TCP, RX + TX

Bridge USART2 to a TCP socket so any terminal program can talk to it like a real serial port.
**Terminal 1** (same Renode session as 1a, or a fresh one):

```
(monitor) mach create
(machine-0) machine LoadPlatformDescription @platforms/stm32f4_discovery_full.repl
(machine-0) logLevel -1 sysbus.gpioPortD.UserLED
(machine-0) sysbus LoadELF @build/firmware.elf
(machine-0) emulation CreateServerSocketTerminal 3456 "uart_term" false
(machine-0) connector Connect sysbus.usart2 uart_term
(machine-0) start
```

**Terminal 2** — pick **one** of the following to attach to the socket. They're alternatives, not
steps; `nc` is the simplest.

*Option A — `nc` (or `telnet`), dials the TCP socket directly:*

```
$ nc localhost 3456
```

*Option B — `picocom`, if you'd rather use a real serial terminal.* It can't dial a TCP socket —
it only accepts a TTY device path (`picocom [options] <tty port device>`) — so bridge the socket
to a PTY with `socat` first (`brew install socat picocom` on macOS, `sudo apt install socat
picocom` on Debian/Ubuntu):

```
$ socat -d -d pty,raw,echo=0,link=/tmp/uart_pty tcp:localhost:3456 &
$ picocom /tmp/uart_pty
```

(Exit picocom with `Ctrl-A Ctrl-X`; kill the backgrounded `socat` afterward with `fg` + Ctrl-C, or
`kill %1`.)

You'll see the boot banner scroll in, then type `rate 500` + Enter:

```
=== STM32F4DISCOVERY blink demo ===
Type 'rate <period_ms>' + Enter to change blink speed.
  Example: rate 500   (2 Hz)
  Example: rate 2000  (0.5 Hz, default)
> 
blink: LED ON   period=2000 ms
> 
rate 500
OK: period=500 ms
> 
blink: LED OFF  period=500 ms
```

If you kept Phase 1a's `logLevel` line in this session, you'll also see the LED log lines
speed up in Terminal 1 at the same moment — both mechanisms compose cleanly.

## Phase 2 — Script it: `scripts/full_demo.resc`

Everything from 1a and 1b, captured as one script with a comment above every command:

```
$ renode --console scripts/full_demo.resc
```

(or `renode scripts/full_demo.resc` if you want the GUI windows too — both work). This runs to
completion (including `start`) and then leaves the Monitor interactively open — it does **not**
exit on its own; type `quit` when you're done. The TCP bridge from 1b is live immediately, so you
can `nc localhost 3456` in another terminal right after running it, exactly as in Phase 1b — one
command instead of five.

## Phase 3 — GDB debugging

This is the drop-in replacement for OpenOCD+ST-LINK debugging — no board, no ST-LINK, no OpenOCD
required, and the GDB commands are identical to what you'd use on real hardware.

**Terminal 1** — start Renode with a GDB server instead of running the emulation directly. This
also bridges USART2 to a TCP socket like Phase 1b, so you can watch UART output alongside GDB
debugging:

```
$ renode --console
(monitor) mach create
(machine-0) machine LoadPlatformDescription @platforms/stm32f4_discovery_full.repl
(machine-0) sysbus LoadELF @build/firmware.elf
(machine-0) emulation CreateServerSocketTerminal 3456 "uart_term" false
(machine-0) connector Connect sysbus.usart2 uart_term
(machine-0) machine StartGdbServer 3333
```

The GDB server can start while the CPU is halted — connecting GDB implicitly starts the machine.

### Script it: `scripts/full_demo_gdb.resc`

Everything above, captured as one script with a comment above every command:

```
$ renode --console scripts/full_demo_gdb.resc
```

(or `renode scripts/full_demo_gdb.resc` for the GUI windows). Like Phase 2's script, this leaves
the Monitor interactively open afterward rather than exiting — type `quit` when you're done
debugging. The GDB server on port 3333 and the UART bridge on port 3456 (`nc localhost 3456`, or
picocom via Phase 1b's `socat` bridge) are both live immediately, so you can jump straight to
Terminal 2 below.

**Terminal 2**:

```
$ gdb-multiarch build/firmware.elf
# arm-none-eabi-gdb build/firmware.elf # on macos
(gdb) target remote :3333
(gdb) break main
(gdb) continue
(gdb) print g_half_period_ms
(gdb) next
(gdb) info registers pc
(gdb) detach
```

Same commands as the hardware OpenOCD workflow (`break`, `continue`, `step`/`next`, `print
<global>`, `info registers`, `detach`) — the only real difference is the backend (full emulation
instead of physical SWD), same port convention either way. `g_ticks` is another useful global to
inspect alongside `g_half_period_ms`.

## Phase 4 — Automated tests (Robot Framework)

Three separate test files, each exercising a different mechanism:

- [`tests/test_blink.robot`](tests/test_blink.robot) — asserts the LED actually toggles at 1 Hz,
  using Renode's `Create LED Tester` / `Assert LED State` keywords directly against the GPIO
  peripheral's state (no UART involved at all).
- [`tests/test_uart_tx.robot`](tests/test_uart_tx.robot) — asserts the boot banner and blink
  messages appear over UART with the correct content and cadence (using
  `emulation GetTimeSourceInfo` virtual-time assertions).
- [`tests/test_uart_rx.robot`](tests/test_uart_rx.robot) — drives the `rate <ms>` command over
  UART (valid change, out-of-range value, non-numeric value, unknown command) and asserts the
  firmware responds correctly and keeps running.

First, activate the `renode-venv` set up in [Installation](#installation) — it already has
`robotframework`/`psutil` installed; don't `pip install` anything yourself, the system Python is
externally managed:

```bash
cd first_renode
source ~/renode_portable/renode-venv/bin/activate
```

### Run one test first

Before running the whole suite, run just `test_blink.robot` as a quick smoke test:

```bash
renode-test tests/test_blink.robot
```

If you get an error about some module not found, run the suggested pip command to install that module within the virtual environment (which, you're already in).

```
Preparing suites
Will run the following 1 test files:
  - tests/test_blink.robot

Starting suites
Running suite on Renode pid 39543 using port 49152: tests/test_blink.robot
+++++ Starting test 'test_blink.LED Should Blink At One Hertz'
+++++ Finished test 'test_blink.LED Should Blink At One Hertz' in 24.71 seconds with status OK
Suite tests/test_blink.robot finished successfully in 25.1 seconds.
+++++ Finished suite 1/1
Cleaning up suites
Closing Renode pid 39543
Renode pid 39543 closed
Aggregating all robot results
Output:  .../first_renode/robot_output.xml
Log:     .../first_renode/log.html
Report:  .../first_renode/report.html
Tests finished successfully :)
```

What this is telling you:

- `Running suite on Renode pid 39543 using port 49152` — `renode-test` spawned its own headless
  Renode instance and is driving it as a Robot Framework remote library (see
  [`tests/README_Tests.md`](tests/README_Tests.md) for how that works); this isn't the same
  process as any Renode session you started manually in earlier phases.
- `Starting test '...'` / `Finished test '...' ... status OK` — one line per `*** Test Cases ***`
  entry in the file; `test_blink.robot` only has the one. `OK` means every keyword in it (the
  `Assert LED State` / `Should Contain` calls) passed; a failure would say `FAIL` here along with
  the keyword and reason.
- The **~25 second** run time is wall-clock time `renode-test` took to execute the test, not the
  ~2 seconds of *virtual* firmware time the test actually asserts against — same distinction as
  the Phase 1a timestamp gotcha above.
- `Output` / `Log` / `Report` — `robot_output.xml`, `log.html`, and `report.html`, written to the
  current directory (`.gitignore`d). `report.html` is the most useful to open by hand; it's a
  clickable pass/fail summary per test case.
- `Tests finished successfully :)` — `renode-test`'s own final status line, printed only if every
  test in the run passed.

### Run all three

```bash
renode-test tests/test_blink.robot tests/test_uart_tx.robot tests/test_uart_rx.robot
```

Same output shape as above, just one more `+++++ Starting test` / `Finished test` pair per test
case across all three files (5 total). Expect `Tests finished successfully :)` at the end.

## Uninstalling Renode

Installed the way this README describes, Renode lives entirely in your home directory — no
system-wide files, no launch agents, no `sudo` was ever used, so there's nothing privileged to
undo. Remove it in these steps:

**1. The install directory** — emulator, venv, and the downloaded archive, all under one path:

```
rm -rf ~/renode_portable
```

**2. The `PATH` entry** you added during install:

- **macOS:** delete the `export PATH="$HOME/renode_portable/Renode.app/Contents/MacOS:$PATH"`
  line from `~/.zshrc`.
- **Linux:** delete whatever line you added pointing Renode into `PATH` (if any).

**3. Renode's config, Monitor history, and on-demand binary cache** — created on first run,
*outside* `~/renode_portable`:

| Path | OS | What it holds |
|------|-----|---------------|
| `~/Library/Application Support/renode/` | macOS | `config`, Monitor `history`, `cached_binaries/` (blobs Renode fetches as needed) |
| `~/.config/renode/` | Linux | same `config` + `history` (honors `$XDG_CONFIG_HOME`) |
| `~/.net/renode/` | macOS, and Linux if `renode` is a self-contained binary | ~160 MB — the bundled .NET runtime the portable `renode` unpacks on first launch |

```
# macOS
rm -rf ~/Library/Application\ Support/renode ~/.net/renode
# Linux
rm -rf ~/.config/renode
[ -d ~/.net/renode ] && rm -rf ~/.net/renode
```

`~/.net/` can also hold extraction caches for other .NET single-file apps — only remove its
`renode` subdirectory, never the whole `~/.net`.

**4. Test artifacts in this repo** (all `.gitignore`d — safe to delete anytime):

```
rm -rf robot_output.xml log.html report.html logs/ snapshots/
```

**If you used Homebrew instead** (the Intel-Mac fallback in [Installation](#macos)):

```
brew uninstall renode        # or renode-nightly
brew untap renode/tap
```

Homebrew keeps its own bundled Python venv inside the formula's prefix, so `brew uninstall`
takes that with it — there's no separate `renode-venv` to clean up in that case.

**Optional Linux GTK/X11 packages** — if you ran the guide's `apt` dependency list and want
them gone, `apt remove` only the ones nothing else needs (`policykit-1`, `libgtk2.0-0t64` /
`gtk-sharp3`, `screen`, `uml-utilities`). Leave `libc6-dev` / `libicu-dev` / `python3` — other
things almost certainly depend on them.
