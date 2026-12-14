# Tests

Automated regression tests for the STM32F4DISCOVERY blink+UART firmware, run entirely inside
Renode (no board required). See the main [README.md](../README.md)'s Phase 4 section for the
one-line command to run all three files; this document explains how the Robot Framework
integration works and walks through what each test actually checks.

## How Robot Framework fits in here

These `.robot` files aren't run with plain `robot` — they're run with Renode's own
`renode-test` wrapper (installed alongside `renode` by [setup part 1B, ARM toolchain and Renode](https://github.com/ColoradoEmbeddedAI/setup/blob/main/parts/1B-arm-toolchain-and-renode.md)),
which:

1. Starts a Renode instance (or reuses one already running) and exposes it to Robot Framework as
   a "remote library" over a local port. That's why none of these files have a `*** Settings ***`
   section with a `Library` import — `renode-test` injects Renode's keyword set automatically.
2. Runs each `.robot` file's `*** Test Cases ***` against that instance, using keywords like
   `Execute Command` to send Monitor commands and specialized "tester" keywords
   (`Create LED Tester`, `Create Terminal Tester`, ...) to make assertions about peripheral state.
3. Reuses the same Renode process across multiple suite files passed on one command line —
   confirmed by running the suite locally: the first file starts a fresh Renode process, and the
   next files attach to it rather than starting new ones. `mach create` at the top of each test
   case is what gives each one an isolated machine within that shared process.
4. Aggregates results into `robot_output.xml`, `log.html`, and `report.html` in the current
   directory (all `.gitignore`d — see [../.gitignore](../.gitignore)).

### Keywords used across all three files

| Keyword | What it does |
|---------|--------------|
| `Execute Command` | Runs an arbitrary Renode Monitor command (same commands as the interactive console in the main README). Its text output can be captured into a variable, e.g. `${t}=  Execute Command  emulation GetTimeSourceInfo`. |
| `Start Emulation` | Robot equivalent of the Monitor's `start` — begins running the machine(s) created so far. |
| `Create LED Tester` | Attaches a tester to an LED peripheral path (e.g. `sysbus.gpioPortD.UserLED`); `defaultTimeout` sets how long subsequent `Assert LED State` calls will wait by default. |
| `Assert LED State` | Waits for (or immediately checks, if `timeout=0`) the LED to reach a given boolean state; fails the test if it times out. |
| `Create Terminal Tester` | Attaches a tester to a UART peripheral (e.g. `sysbus.usart2`) for line-based text assertions; `timeout` sets the default wait for `Wait For Line On Uart`. |
| `Wait For Line On Uart` | Blocks until the given literal string appears as a line of UART output, within the tester's timeout; fails otherwise. |
| `Write Char On Uart` | Sends a single character to the UART tester's peripheral (there's no built-in "send line" keyword — see `test_uart_rx.robot`'s custom `Send Line` keyword below). |
| `Should Contain` | Standard Robot Framework built-in; used here to assert a substring appears in `Execute Command`'s captured output (e.g. checking `Elapsed Virtual Time` text). |

All virtual-time assertions use `emulation GetTimeSourceInfo` / `machine GetTimeSourceInfo`
(see note in `test_blink.robot` below) — the same Monitor command documented in the main README's
Phase 1a gotcha for checking emulated time instead of trusting host wall-clock log timestamps.

---

## `test_blink.robot`

Purpose: verify the LED physically toggles once per second (1000 ms half-period, 2000 ms full
period, i.e. a 0.5 Hz blink; "One Hertz" in the test name is the toggle rate),
checked purely against the GPIO peripheral's state — no UART involved at all.

```
LED Should Blink At One Hertz
    Execute Command              mach create
    Execute Command              machine LoadPlatformDescription @/home/.../stm32f4_discovery_full.repl
    Execute Command              sysbus LoadELF @/home/.../build/firmware.elf

    Create LED Tester            sysbus.gpioPortD.UserLED   defaultTimeout=2

    Assert LED State             false   0

    Start Emulation

    Assert LED State             true
    ${ts}=  Execute Command      machine GetTimeSourceInfo
    Should Contain                ${ts}   Elapsed Virtual Time: 00:00:01.

    Assert LED State             false
    ${ts2}=  Execute Command     machine GetTimeSourceInfo
    Should Contain                ${ts2}  Elapsed Virtual Time: 00:00:02.
```

Walkthrough:

1. `mach create` / `LoadPlatformDescription` / `LoadELF` — same three setup commands as every
   manual workflow in the main README, just issued through `Execute Command` instead of typed
   into a console.
2. `Create LED Tester ... defaultTimeout=2` — binds a tester to `UserLED` with a 2-second default
   wait window for the `Assert LED State` calls that don't specify their own timeout.
3. `Assert LED State false 0` — before the emulation even starts, confirm the LED's reset-state
   value is off, checked immediately (`timeout=0`, no waiting).
4. `Start Emulation` — begins running.
5. `Assert LED State true` — waits (up to the 2s default) for the first toggle, at the firmware's
   1000 ms half-period. Immediately after, `machine GetTimeSourceInfo` confirms the emulated
   clock actually reads ~1 second elapsed — this is the automated equivalent of the manual
   `emulation GetTimeSourceInfo` check described in the main README.
6. `Assert LED State false` — waits for the second toggle back off, confirmed at ~2 seconds
   elapsed.

**Inconsistency worth knowing about:** unlike the other two test files, this one hardcodes
absolute paths for the platform/ELF instead of using `${REPL}`/`${ELF}` variables, and it queries
time via `machine GetTimeSourceInfo` rather than `emulation GetTimeSourceInfo`. Both command forms
work (verified directly against Renode), so this isn't a bug, just a naming/style inconsistency —
worth aligning if this file is next touched.

---

## `test_uart_tx.robot`

Purpose: verify UART *output* — both content (boot banner text) and cadence (blink messages
land at the correct virtual-time offsets).

```
*** Variables ***
${UART}     sysbus.usart2
${ELF}      @/home/.../build/firmware.elf
${REPL}     @/home/.../platforms/stm32f4_discovery_full.repl
```

Unlike `test_blink.robot`, paths are pulled from variables at the top of the file — the intended
pattern for any new test file added here.

### `Boot Banner Is Printed`

```
Execute Command          mach create "tx"
Execute Command          machine LoadPlatformDescription ${REPL}
Execute Command          sysbus LoadELF ${ELF}
Create Terminal Tester   ${UART}    timeout=5
Start Emulation

Wait For Line On Uart    === STM32F4DISCOVERY blink demo ===
Wait For Line On Uart    Type 'rate <period_ms>' + Enter to change blink speed.
```

`mach create "tx"` names the machine explicitly (rather than the default `machine-0`/`machine-1`
auto-naming) so multiple test cases in the same Renode process don't collide. A `Terminal Tester`
is created with a 5-second default timeout, then the test simply asserts the first two lines of
the boot banner appear in order.

### `Default Blink Period Is 1000 ms Per Toggle`

```
Wait For Line On Uart    blink: LED ON${SPACE*3}period=2000 ms
${t1}=                   Execute Command    emulation GetTimeSourceInfo
Should Contain           ${t1}    Elapsed Virtual Time: 00:00:01

Wait For Line On Uart    blink: LED OFF${SPACE*2}period=2000 ms
${t2}=                   Execute Command    emulation GetTimeSourceInfo
Should Contain           ${t2}    Elapsed Virtual Time: 00:00:02

Wait For Line On Uart    blink: LED ON${SPACE*3}period=2000 ms
${t3}=                   Execute Command    emulation GetTimeSourceInfo
Should Contain           ${t3}    Elapsed Virtual Time: 00:00:03
```

`${SPACE*3}` / `${SPACE*2}` reproduce the firmware's exact column alignment in
`blink: LED ON   period=2000 ms` / `blink: LED OFF  period=2000 ms` (3 vs. 2 spaces, since `ON`
is shorter than `OFF`) — `Wait For Line On Uart` matches the literal line, so the padding has to
match exactly. Each of the three toggles is checked against `emulation GetTimeSourceInfo` to
confirm it lands at 1s/2s/3s of virtual time, i.e. the firmware's default 2000 ms period is
actually 1000 ms between toggles, not drifting.

---

## `test_uart_rx.robot`

Purpose: exercise the `rate <ms>` UART command — both the valid-input path and the error-handling
paths — and confirm the firmware doesn't get stuck after bad input.

```
*** Keywords ***
Send Line
    [Arguments]    ${line}
    ${chars}=    Evaluate    list($line)
    FOR    ${ch}    IN    @{chars}
        Write Char On Uart    ${ch}
    END
    Write Char On Uart    \n
```

Since Renode's UART tester only exposes `Write Char On Uart` (one character at a time), this file
defines its own `Send Line` keyword: split the string into characters with `Evaluate    list(...)`,
send each one, then send a trailing `\n` to submit the line — mirroring how a human typing into a
serial terminal would send a command.

### `Rate Command Changes Blink Period`

```
Wait For Line On Uart    Example: rate 2000

Send Line                rate 500
Wait For Line On Uart    OK: period=500 ms

# After "rate 500" the half-period is 250ms; the firmware must keep blinking
Wait For Line On Uart    blink: LED
Wait For Line On Uart    blink: LED
```

Waits for the boot banner's usage hint (confirming the prompt is ready), sends `rate 500`, checks
the firmware's `OK: period=500 ms` acknowledgement, then waits for two more blink messages to
prove the firmware is still actively toggling at the new (faster) rate rather than hanging.

### `Rate Command Rejects Out Of Range Value`

```
Send Line                rate 99999
Wait For Line On Uart    ERR: range 200-20000 ms

Send Line                rate abc
Wait For Line On Uart    ERR: 'rate' needs a number

Send Line                bogus
Wait For Line On Uart    ERR: unknown command.

# firmware must survive malformed input and keep blinking
Wait For Line On Uart    blink: LED
```

Drives three distinct invalid-input cases through the same command handler — out-of-range numeric
value, non-numeric value, and an unrecognized command entirely — checking the exact error string
for each, then confirms the firmware is still blinking afterward (i.e. none of the bad input paths
crashed or wedged the RX handling loop).

---

## Notes

- All three files pass as of this writing (`renode-test tests/test_blink.robot
  tests/test_uart_tx.robot tests/test_uart_rx.robot` → `Tests finished successfully :)`,
  5 test cases total).
- Test run time is real (wall-clock) time, not virtual time, and can be significantly longer than
  the virtual durations being tested — e.g. `Default Blink Period Is 1000 ms Per Toggle` only
  asserts 3 seconds of *virtual* time but took ~30 real seconds in a local run. Don't use test
  duration as a proxy for the firmware's actual timing; that's exactly what the
  `emulation`/`machine GetTimeSourceInfo` assertions inside the tests are for.

---

## Driving a Button (hypothetical — not in the current firmware)

The current firmware never reads the user button, so there's no test for it today. But the board
platform already models it — both Renode's stock `stm32f4_discovery.repl` and this project's
[`stm32f4_discovery_full.repl`](../platforms/stm32f4_discovery_full.repl) (via `using`) wire it up
identically to the real hardware's B1 button:

```
UserButton: Miscellaneous.Button @ gpioPortA
    -> gpioPortA@0
```

That's `sysbus.gpioPortA.UserButton`, tied to GPIOA pin 0 — same pin as the real STM32F4Discovery.
This section covers what it would take to drive it, in case a future version of the firmware adds
button handling (e.g. "press the button to double the blink rate," mirroring how `rate <ms>`
already changes it over UART).

### What the firmware would need

Nothing Renode-specific — the same EXTI0 interrupt setup (or a polled `GPIOA->IDR` bit-0 read)
you'd write for real hardware, then the same kind of period-changing logic the `rate` command
already uses in `first_embedded`. Renode simulates the GPIO/EXTI/NVIC chain generically, so no
platform-file changes should be needed for a button-driven interrupt to reach the CPU — this
project's `.repl` only overrides SysTick and adds CCM RAM (see [../README.md](../README.md#the-platform-file)),
neither of which affects GPIOA/EXTI.

### Commands to drive the button

The button peripheral (`Miscellaneous.Button`) isn't one of Renode's dedicated "tester" types —
there's no `Create Button Tester` keyword the way there is for LEDs or terminals. Instead, drive
it directly with `Execute Command`, the same way `test_blink.robot` issues raw Monitor commands
for setup. Confirmed working against `sysbus.gpioPortA.UserButton`:

| Command | Effect |
|---------|--------|
| `sysbus.gpioPortA.UserButton Press` | Drives the pin to the pressed level and holds it (use this if you need to test a hold/long-press duration). |
| `sysbus.gpioPortA.UserButton Release` | Releases it back to the resting level. |
| `sysbus.gpioPortA.UserButton PressAndRelease` | Presses and immediately releases — the simple "one button tap" case, and the one you'd use for a quick press-to-toggle test. |

In a Robot Framework test, that's just:

```
Execute Command    sysbus.gpioPortA.UserButton PressAndRelease
```

### Asserting the LED sped up afterward

Reuse the same `Create LED Tester` / `Assert LED State` pattern `test_blink.robot` already uses,
just with a shorter timeout matching the new, faster period. For example, if a button press were
expected to halve the period from 2000 ms to 1000 ms (500 ms half-period instead of 1000 ms):

```
Create LED Tester            sysbus.gpioPortD.UserLED   defaultTimeout=2

Start Emulation

# baseline: confirm it's blinking at the original rate first
Assert LED State             true
Assert LED State             false

Execute Command              sysbus.gpioPortA.UserButton PressAndRelease

# after the press, toggles should now arrive within ~0.5s instead of ~1s;
# a 2s timeout would still pass even if the rate hadn't changed, so tighten it
Assert LED State             true    1
Assert LED State             false   1
```

The key idea: `Assert LED State`'s timeout argument is also your assertion about *speed*, not just
eventual correctness — a generous timeout would still pass on unchanged (slower) firmware, so pick
one just above the *expected new* half-period. For a more precise check (rather than relying on a
timeout that merely *doesn't fail*), capture timestamps around the press the same way
`test_uart_tx.robot` does for the UART-driven rate change:

```
Execute Command              sysbus.gpioPortA.UserButton PressAndRelease
Assert LED State             true
${t1}=  Execute Command      machine GetTimeSourceInfo
Assert LED State             false
${t2}=  Execute Command      machine GetTimeSourceInfo
# then compute/assert (t2 - t1) is ~500ms instead of ~1000ms
```

`emulation`/`machine GetTimeSourceInfo` only returns a formatted string (`Elapsed Virtual Time:
HH:MM:SS.ffffff`), so an exact delta check would need `Should Contain` against a specific expected
value (as the existing tests do) rather than real arithmetic — unless the string is parsed and
converted to seconds first with Robot Framework's `Evaluate`.
