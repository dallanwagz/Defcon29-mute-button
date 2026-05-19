# Defcon29-mute-button — a hacked DEF CON 29 badge as a FOSS 4‑button Stream Deck

> **Pitch in 30 seconds.** The DEF CON 29 badge is a Cortex‑M0+ with four
> tactile buttons, four RGB LEDs, USB CDC + HID, and ~56 KB of flash. This
> fork turns it into a productivity dongle: the **bottom‑right LED tracks
> your Microsoft Teams mute state in real time**, the **four buttons drive
> 15+ apps** (Teams, Slack, Outlook, Jira, GitHub, ChatGPT, Claude, …) via
> context‑aware bridges, and the **LEDs run firmware animations** that beat
> with audio, flash on press, or do anything you can encode in 13 bytes
> over the serial side‑channel. There is also a browser config UI
> ([live](https://dallanwagz.github.io/Defcon29-mute-button/)) so you can
> retune it without a terminal.

<!--
  DEMO-GIF-SLOT — drop a lo-fi phone capture at docs/demo.gif and
  replace the next paragraph with: ![DC29 Teams mute demo](docs/demo.gif)
-->

_Demo recording pending — for now, see the design walk‑through in
[SESSION_CONTEXT.md](SESSION_CONTEXT.md) and the WebSerial UI live at
<https://dallanwagz.github.io/Defcon29-mute-button/> (it has a built‑in
**Try demo mode** button for first‑time visitors without a badge attached)._

---

## What this is and isn't

**This is** a personal hardware‑hacking fork of the open‑source DEF CON 29
badge firmware, plus a Python package (`dc29/`), a Textual TUI, and a
WebSerial config UI. It is FOSS, it is unsponsored, and it is intended to
be reproducible by another badge owner in an afternoon.

**This is _not_ a Stream Deck.** [Elgato's Stream Deck](https://www.elgato.com/us/en/p/stream-deck-mk2)
is a polished commercial product with a customer‑success team, an SDK, a
plugin marketplace, and a hardware design built around a much larger
button matrix and per‑button LCDs. If you need any of that, buy a Stream
Deck — it's great at what it does.

This project optimises for a different set of constraints:

- You already own (or can find) a DEF CON 29 badge and would rather hack it
  than buy something new.
- You want everything — firmware, host bridges, web UI — to be open and
  modifiable by a single engineer in a weekend.
- You're willing to trade button count and per‑key LCDs for **four LEDs
  that animate beautifully**, **a real microcontroller you can flash from
  source**, and **a positional‑color muscle‑memory scheme** that works
  across every app you wire up.
- You want a defensible disclosure story for HID‑injection, audio
  loopback, and Teams Local API integration, all in one repo.

If the trade lands well for you, read on.

> ⚠ **Safety: one bridge has a photosensitive‑epilepsy hazard.** The
> `beat-strobe` bridge fires rapid flashing light on detected beats. It is
> **off by default** and refuses to run without an explicit opt-in
> (`--allow-strobe`, a TUI confirm modal, or a config flag). Read
> [`SAFETY.md`](./SAFETY.md) before enabling it, recording it, or showing
> it to anyone else.

---

## Positional‑color system (the muscle‑memory rule)

Every page in every app — Teams, Slack, Outlook, Jira, ChatGPT, the audio
visualizer, the games — keeps the **same color in the same physical
position**. Build the habit once, use it everywhere.

```
              ┌─────────────────┐
              │  USB‑C (top)    │
              ├─────────────────┤
              │                 │
              │   [B1]    [B2]  │   B1 top‑left   ── GREEN     create / confirm / save
              │  green    blue  │   B2 top‑right  ── BLUE      status / toggle / visibility
              │                 │
              │   [B3]    [B4]  │   B3 bottom‑left  ── AMBER   navigate / find / search
              │  amber    red   │   B4 bottom‑right ── RED     destructive / exit / mute
              │                 │
              └─────────────────┘
```

The mute LED lives on **B4 by design** — the dynamic state (red = muted,
green = live in meeting) lands on the positional red slot rather than
overriding a different color. See
[SESSION_CONTEXT.md → Color semantics](SESSION_CONTEXT.md#color-semantics--option-a-positional-strict)
for the full rationale and the one intentional violation (Teams B1
leave‑call).

---

## 30‑minute build path

The fastest path from "I have a badge" to "the bottom‑right LED tracks my
Teams mute state":

1. **Flash the firmware (10 minutes).**
   Build on macOS with the bundled Makefile — full setup is in
   [`BUILD_MACOS.md`](BUILD_MACOS.md). One‑liner once the toolchain is on
   PATH:
   ```
   cd Firmware/Source/DC29
   make           # → build/DC29.uf2
   make flash     # hold B4, plug in; the script does the rest
   ```
   Windows users continue to use the original Microchip Studio project
   (`Firmware/Source/Defcon29.atsln`) — nothing in the cproj was changed.

2. **Install the Python bridges (5 minutes).**
   ```
   pip install -e ".[hotkey]"
   ```
   Optional extras: `.[tui]` for the cyberpunk TUI, `.[audio]` for the
   FFT‑driven audio‑reactive bridge (needs
   [BlackHole](https://github.com/ExistentialAudio/BlackHole)).

3. **Pair Teams (10 minutes).**
   Open Teams, join any meeting, then `dc29 flow -v`. Teams pops a
   "New connection request" dialog → Allow. Token is saved to
   `~/.dc29_teams_token`. Full walkthrough including the Elgato port‑8124
   conflict and stale‑token recovery: [`CLAUDE.md`](CLAUDE.md#dc29-badge-python-package-dc29).

4. **Optional — make it autostart (5 minutes).**
   ```
   dc29 autostart install
   ```

If you'd rather poke at the badge from a browser instead of a terminal,
the WebSerial UI at
<https://dallanwagz.github.io/Defcon29-mute-button/> exposes every
firmware command (LEDs, effects, beeps, vault, TOTP, modifier table, app
bridges) and now has a **"Try demo mode"** button so you can click around
the UI without a badge attached. Real‑WebSerial flow is unchanged — auto
demo‑mode only engages if you dismiss the port picker or your browser
lacks Web Serial.

---

## Working conventions and design history

Three documents you should skim before sending a PR or running a long
experiment in this repo:

- **[`SESSION_CONTEXT.md`](SESSION_CONTEXT.md)** — verbatim design
  decisions and the rationale behind every architectural choice. Read this
  first if you're tempted to remove the TTL cache, change the positional
  colors, or refactor the bridge priority chain. The answers to "why is
  this the way it is?" are mostly in here.

- **[`AGENTS.md`](AGENTS.md)** — short working‑conventions doc for
  contributors (human or AI). Points at [`CLAUDE.md`](CLAUDE.md) for the
  full setup‑and‑gotchas writeup.

- **[`CLAUDE.md`](CLAUDE.md)** — load‑bearing build/flash/test reference.
  Includes the firmware build invariants (chip define, linker script,
  `-fcommon`, `-flto`), the EEPROM discipline rule, the Playwright
  hard‑rule for any `web/dc29-config/**` change, and the Teams pairing
  recipe.

Other focused references:
[`BUILD_MACOS.md`](BUILD_MACOS.md),
[`LED_TAKEOVER_DESIGN.md`](LED_TAKEOVER_DESIGN.md),
[`VALIDATION_NOTES.md`](VALIDATION_NOTES.md),
[`WINDOWS_BUILD_HANDOFF.md`](WINDOWS_BUILD_HANDOFF.md).

---

## Long‑form writeups

<!--
  WRITEUP-SITE-SLOT — once the mkdocs site is deployed, replace the
  body of this section with a single link to the published site.
-->

A multi‑post writeup series — protocol reverse‑engineering, firmware
build pipeline on macOS, the LED takeover state machine, the
positional‑color UX rationale, and a defensive look at HID injection +
audio loopback — is being staged. Until the published site lands, the
source posts live in [`docs/spine/`](docs/spine/) and the
deeper‑dive material in [`docs/hacker/`](docs/hacker/).

---

## Original DEF CON 29 badge (upstream)

This fork is built on top of MK Factor's open‑source DEF CON 29 badge
firmware. The original repo, hardware design files, bootloader, and
challenge sources live at
<https://github.com/compukidmike/Defcon29> — please credit MK Factor and
the DEF CON 29 badge team when you share work derived from this fork.

The base hardware (verbatim from the upstream README):

> The main microcontroller is an ATSAMD21G16B. It has 64 KB of flash and
> 8 KB of RAM. The first 8 KB of flash is used for the bootloader,
> leaving 56 KB for the main program. The bootloader is write‑protected
> by internal fuses; removing it requires SWD.

Compiled stock `.uf2` files are still under `Firmware/Compiled/` for
anyone who wants to revert.

To enter the bootloader from any firmware (stock or this fork): **hold
the bottom‑right button while plugging in USB**, then drag the `.uf2`
onto the mass‑storage volume that appears. Release the button as soon as
the drive mounts — holding it across the reboot can trap the badge in
DFU.

## Cool things other people have made for the badge

(Not verified — use at your own risk.)

* Music — <https://github.com/duck-37/dc29-badge-stuff>

If you build something on top of this fork, open a PR adding yourself to
the list, or reach out and I'll add it.
