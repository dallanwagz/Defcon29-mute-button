# DEF CON 29 Badge — Macro Keypad Fork

> **Four buttons. One badge. Every app on your desktop, muscle-memory mapped.**

This fork turns the [DEF CON 29 conference badge](https://github.com/compukidmike/Defcon29) into a
four-button macro keypad with a positional color system, a live TUI companion, WebSerial config UI,
and 15+ app bridges — all open-source, no proprietary hardware, no subscription.

**[Try the web UI without a badge →](https://dallanwagz.github.io/Defcon29-mute-button/)**

---

## What it does

- **Positional color system** — every app maps the same four colors to the same four positions.
  Your hands learn the grid once; the behavior shifts per app automatically.
- **Focus-driven switching** — Python watches which window is in front and re-flashes the badge
  LEDs to match the current app's color profile. No manual switching.
- **TUI companion** — a terminal panel that shows which page is active, what each button does,
  and live LED state. It's the RTFM you'll actually read.
- **WebSerial config UI** — browser-based key remapper and bridge editor. No badge required to
  explore it; the front-door demo lets you click around before connecting anything.

```
┌──────────┬──────────┐
│ B1       │ B2       │   B1 Top-left     Green  — Create / save / confirm
│ 🟢 Green  │ 🔵 Blue   │   B2 Top-right    Blue   — Status / toggle / communicate
├──────────┼──────────┤   B3 Bottom-left  Amber  — Navigate / find / jump
│ B3       │ B4       │   B4 Bottom-right  Red    — Destructive / exit / close
│ 🟡 Amber  │ 🔴 Red    │
└──────────┴──────────┘
```

The positional rule is strict by design — muscle memory across 15+ apps is worth the occasional
imperfect semantic fit. See [SESSION_CONTEXT.md](SESSION_CONTEXT.md) for the full rationale.

---

## 30-minute build path

**macOS** (Apple Silicon validated):

```bash
# 1. Cross-compiler
brew install --cask gcc-arm-embedded
export PATH="$HOME/opt/arm-gnu-toolchain/Payload/bin:$PATH"

# 2. Build firmware
cd Firmware/Source/DC29
make          # → build/DC29.uf2

# 3. Flash
make flash    # hold bottom-right button, plug in badge — script handles the rest
```

Full instructions, including inner-loop `make dev` and console setup: **[BUILD_MACOS.md](BUILD_MACOS.md)**

Windows users: use Microchip Studio 7.0 — see [WINDOWS_BUILD_HANDOFF.md](WINDOWS_BUILD_HANDOFF.md).

---

## What this is not

This is a **badge hack**, not a Stream Deck replacement. A few honest differences:

| | This fork | Stream Deck |
|---|---|---|
| Hardware | DEF CON 29 badge ($0 if you have one) | $150–$250 dedicated hardware |
| Buttons | 4 physical + LED feedback | 6–32 LCD buttons |
| Config UI | WebSerial browser app | Elgato desktop app |
| Ecosystem | DIY bridges, open protocol | Polished plugin marketplace |
| Vibe | Cyberpunk hacker tool | Consumer productivity peripheral |

If you want a polished experience out of the box, buy the Stream Deck — it's excellent at what it
does. If you want a programmable 4-button macro keypad built from a DEF CON badge you already own,
you're in the right place.

---

## Getting started

```bash
# Python environment (macOS/Linux)
python3 -m venv .venv
.venv/bin/pip install -e ".[dev]"

# Run the bridge daemon (watches focus + drives badge)
.venv/bin/dc29 flow

# TUI companion (open in a separate terminal pane)
.venv/bin/dc29 tui
```

The TUI shows the active page, each button's current action, and live LED state. Keep it open in
an iTerm2 tab — it's the running user guide.

---

## Reference

| File | Purpose |
|------|---------|
| [SESSION_CONTEXT.md](SESSION_CONTEXT.md) | Design rationale, verbatim user decisions, architecture narrative |
| [CLAUDE.md](CLAUDE.md) | Working conventions for AI-assisted development on this repo |
| [BUILD_MACOS.md](BUILD_MACOS.md) | macOS firmware build + flash procedure |
| [docs/](docs/) | Engineering docs, writeup series |

---

## Original badge

Hardware and original firmware by **MK Factor**. This fork adds the macro-keypad layer on top;
the original badge challenge/game functionality is preserved.

Original repo: https://github.com/compukidmike/Defcon29
Original firmware notes below.

<details>
<summary>Original firmware notes (MK Factor)</summary>

Compiled .uf2 files can be found under `Firmware/Compiled`. To flash: hold the bottom-right button
while plugging into USB. The badge mounts as mass storage — drag the `.uf2` onto it.

The main microcontroller is an ATSAMD21G16B: 64 KB flash, 8 KB RAM. First 8 KB is the bootloader
(write-protected by fuses).

To generate your own .uf2 from a compiled `.hex`:

```bash
python3 utils/uf2conv.py Firmware/Source/DC29/Debug/KEYBOARD_EXAMPLE1.hex -o HACKED_BADGE.uf2
```

Microchip Studio 7.0 install files: https://media.defcon.org/DEF%20CON%2029/DEF%20CON%2029%20badge/

</details>

---

## Cool things others have made

- Music playback: https://github.com/duck-37/dc29-badge-stuff
  *(unverified — use at your own risk)*
