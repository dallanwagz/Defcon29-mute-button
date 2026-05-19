---
title: 'Turning a DEF CON 29 badge into a four-button keypad'
description: 'The macOS firmware build path for the DEF CON 29 badge — the header trap, the linker-script distraction, GCC 15 + LTO, and a one-command flash.'
author: 'Dallan Wagner'
publisher: 'Mata Faca'
---

# Turning a DEF CON 29 badge into a four-button keypad

> Post 1 of 5 — Mata Faca · *engineer byline: Dallan Wagner*

The DEF CON 29 [badge](https://github.com/compukidmike/Defcon29) is a square of PCB
with four chunky buttons, eight RGB LEDs, a capacitive slider, and a SAMD21
microcontroller running USB. After the con it lives in a drawer. With ~500 lines
of firmware diff and a Python bridge it becomes a real four-button macro pad that
mutes Teams, fires hotkeys into the focused app, and lights up correctly while
it's doing it.

This post is about the *first* step in that journey — getting a `.uf2` you can
drop onto the bootloader, **from macOS**, without owning a Windows machine.
That step burned more hours than the firmware changes that came after. Most of
the time wasn't typing — it was untangling two traps the upstream codebase sets
for you. We can save you those.

The canonical, copy-paste version of this procedure lives in
[`BUILD_MACOS.md`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/BUILD_MACOS.md);
this post tells you *why* it looks the way it does so you can adapt it when
something drifts.

## The setup that makes it Windows-only-by-default

The upstream firmware is a Microchip Studio 7.0 project (`Defcon29.atsln`,
`DC29.cproj`) targeting an ATSAMD21 part. Microchip Studio is Windows only,
and "the build" is whatever the IDE does when you press F7 — opaque preprocessor
defines, opaque linker invocation, opaque toolchain selection. The bundled
toolchain is `arm-none-eabi-gcc 6.3.1` from 2017.

Two things follow from that:

1. To build on macOS we need a Makefile that reproduces the cproj's *effective*
   compile and link command lines.
2. The cproj has settings that don't match the actual silicon. Microchip Studio
   on Windows hid the mismatch behind its own behavior. A clean GCC build does
   not.

That second point is where the hours went.

## Trap 1 — the `__SAMD21G16B__` vs `__SAMD21J18A__` header trap

The badge silicon is an **ATSAMD21G16B**: 56 KB flash, 8 KB RAM, 48-pin TQFP.
The cproj's Release configuration defines the preprocessor symbol
`__SAMD21J18A__`. That part *exists* — it's a different SAMD21 variant with
256 KB flash and 32 KB RAM in a 64-pin package — but the badge does not have it.

ASF's `samd21.h` is an `#elif` chain that picks a device header file based on
which `__SAMD21x__` symbol you defined. If you set `__SAMD21J18A__`, you get
the J18A device header. The J18A header **does not** define
`NVMCTRL_RWW_EEPROM_SIZE`, because that part doesn't have RWW EEPROM. So
`nvm.c` (the EEPROM emulation that the badge actually uses for challenge
progress and macro keymaps) refuses to compile.

The fix sounds trivial: define `__SAMD21G16B__` instead. The trap is that the
*cproj already does this in some places and forgets in others*. If both symbols
are defined at once, the `#elif` chain picks J18A and `nvm.c` fails. The
Windows Microchip Studio Release builds happened to work because of historical
preprocessor ordering and an older toolchain that papered over the conflict.

The macOS Makefile defines **`__SAMD21G16B__` only**. Never both. Never the
other one. If anyone ever sends you a "fix" PR that re-adds `__SAMD21J18A__`,
reject it.

## Trap 2 — `samd21j18a_flash.ld` is the distraction

The same J18A mismatch lurks in the linker config. The cproj's first Release
`<PropertyGroup>` had `<armgcc.linker.miscellaneous.LinkerFlags>` pointing at
`samd21j18a_flash.ld` — the ASF default linker script that ships with the SDK,
which describes the J18A's memory map: **256 KB flash starting at `0x0`**.

The badge's bootloader lives in the first 8 KB of flash. Application code has
to start at **`0x2000`**. The badge has **56 KB** of flash total, not 256 KB.
If you link against the J18A script you produce a `.elf` whose addresses point
at memory the bootloader owns; if it boots at all, it boots into the wrong
place. The Microchip Studio Release config bandaged this by also containing a
*second* `<armgcc.linker.miscellaneous.LinkerFlags>` entry deeper in the cproj
that pointed at the correct script.

**Both linker-flags entries in the cproj have to point at `src/samd21g16b_flash.ld`.**
That's a custom in-tree linker script with:

```ld
MEMORY
{
    rom (rx) : ORIGIN = 0x00000000 + 0x2000, LENGTH = 0x10000 - 0x2000  /* 56 KB */
    ram (rwx) : ORIGIN = 0x20000000, LENGTH = 0x2000                    /* 8 KB */
}
```

`ORIGIN = 0x2000` is the load-bearing detail. Miss it and the bootloader silently
rejects the firmware. From the host, "silently rejects" looks exactly like
"firmware crashed" — the UF2 drive stays mounted, no CDC port enumerates, the
bootloader's heartbeat LED keeps pulsing. We chased imaginary firmware crashes
for hours before realizing the cproj's *first* linker-flags entry was the one
in scope and it was pointing at the J18A script.

If you take one rule from this post: the macOS Makefile bypasses the cproj
entirely. The Makefile invokes the linker with `-T src/samd21g16b_flash.ld`
and that's that.

## Trap 3 — GCC 15 + LTO actually fits

We didn't want to pin to GCC 6.3.1 from 2017 just to match Microchip Studio.
The current Homebrew cask `gcc-arm-embedded` ships **GCC 15.2.1**. Most of the
work to switch toolchains was incidental — newer-warning churn, a handful of
ASF includes that wanted `-fcommon` — but two changes mattered:

1. **`-fcommon`**. GCC 10 changed the default to `-fno-common`. ASF and the
   badge sources rely on multiple translation units declaring the same
   uninitialized global (tentative definitions) and trusting the linker to
   merge them. Without `-fcommon` you get a wall of "multiple definition"
   linker errors. The Microchip Studio toolchain predates the default change,
   which is why it built without the flag.
2. **`-flto`**. GCC 15 with `-Os` is about **440 bytes over** the 56 KB ceiling
   without LTO. Turn LTO on and you reclaim roughly **4.5 KB**. Modern GCC's
   `-flto` is "free" in the sense that you don't have to refactor anything —
   you add the flag to both the compile and link command lines and it works.
   Don't ship without it.

So the modern toolchain choice is GCC 15 + LTO. Cheaper to type than
"GCC 6.3.1, locked forever, behind a Windows-only installer."

## Trap 4 — the `main.h` cproj quirk

A subtler annoyance: the cproj declares `src/main.h` as an ASF-tracked file —
look at the cproj XML and you'll find:

```xml
<file path="src/main.h" framework="" version=""
      source="common/services/usb/class/hid/device/kbd/example/main.h"
      content-id="Atmel.ASF" changed="False" />
```

On Windows, editing `main.h` flips `changed="False"` to `"True"` and Microchip
Studio offers to "restore" your edits from the ASF template the next time the
solution opens. That's why upstream `main.h` still has `_MAIN_H_` style include
guards from the original ASF HID keyboard example: nobody wanted to fight the
IDE.

The macOS path doesn't care. We don't open the cproj. We edit `main.h` like a
normal C header and the Makefile picks it up. If you do round-trip a change
through Windows, just decline Microchip Studio's "restore from framework"
offer.

## The one-command build

Once the traps are out of the way, `make` does the obvious thing:

```bash
brew install --cask gcc-arm-embedded
PKG=$(ls ~/Library/Caches/Homebrew/downloads/*arm-gnu-toolchain*.pkg | head -1)
mkdir -p ~/opt
pkgutil --expand-full "$PKG" ~/opt/arm-gnu-toolchain
export PATH="$HOME/opt/arm-gnu-toolchain/Payload/bin:$PATH"

cd Firmware/Source/DC29
make
```

The Homebrew cask ships an Apple-signed `.pkg`. Its install step needs `sudo`,
which is annoying. Easier: extract it without root with `pkgutil --expand-full`.
Add the `Payload/bin/` directory to your `PATH` and the cross-compiler is
visible.

Build output looks like this (from a clean tree on Apple Silicon, today):

```
   text	   data	    bss	    dec	    hex	filename
  52772	      0	   6784	  59556	   e8a4	build/DC29.elf
Wrote 108032 bytes to build/DC29.uf2
Flash used (.text+.data+.rodata): 52772 bytes (limit 57344 = 56 KB)
```

That last line is the smoke test. **If your flash budget is under 57344 bytes
and the `.uf2` was produced, you have a flashable image.** If the linker reports
`region 'rom' overflowed`, you went over. Drop a feature or sharpen LTO before
trying to flash — the bootloader will reject an image with code in the
bootloader region.

## Flashing without ceremony

Once `make` is green, flashing is a one-liner — *if* you respect the bootloader
button trap. From the repo root:

```bash
make dev    # build → poll for the UF2 drive → copy → reconnect serial
```

…and when prompted:

> Unplug the badge. Hold **B4** (bottom-right). Plug it back in while still
> holding B4. **Release B4 the moment the `DC29Badge` drive appears in Finder.**
> Continue holding it past that point and the bootloader stays in DFU after
> the new firmware writes, which looks exactly like a firmware crash from the
> host side.

The Claude Code slash command [`/flash-badge`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/.claude/commands/flash-badge.md)
wraps the same flow with a 90-second poll on `/Volumes/*/INFO_UF2.TXT`, copies
the `.uf2`, verifies CDC re-enumeration, and reports what changed. It exists
because the button-during-reboot trap fakes "broken firmware" so convincingly
that even after writing it down once, we kept paying for it. Tooling beats
discipline.

## Why this matters beyond DC29

The patterns generalize. Every embedded badge project that ships with a
vendor-IDE-locked toolchain has the same surface area:

- A preprocessor define that selects a device header — and a chance the project
  picked the wrong one.
- A linker script whose memory map encodes the bootloader's expectations —
  and a chance the IDE chose the SDK default instead of the project-local one.
- A toolchain pin that's old enough to hide modern defaults — and a chance
  switching toolchains exposes them.
- A bootloader handoff with a button-state side channel that fakes failures.

The remediation pattern is also the same: write the Makefile, leave the cproj
alone, document the traps in one place, and make the rebuild loop fast enough
that the next person doesn't have to relearn any of this.

## What's next in the series

- **Post 2 — [The positional color system](post-2-positional-color-system.md):**
  why B1 is green, B2 is cool blue, B3 is amber, and B4 is warm red — across
  every app, every time. It looks aesthetic. It's actually a memory trick.
- **Post 3 — [Animation at the firmware level](post-3-firmware-animation.md):**
  the non-blocking takeover loop, the additive-blend "happy accident," and why
  nothing slow runs on the press path.
- **Post 4 — [The bridge architecture](post-4-bridge-architecture.md):** Python
  bridges, focus detection, Teams Local API, a hook chain you can reason about.
- **Post 5 — [Threat-modeling a HID-capable badge](post-5-threat-modeling.md):**
  what an HID-injecting USB device on your daily driver actually grants you —
  and what to do about it.

## References

- **Canonical build instructions:** [`BUILD_MACOS.md`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/BUILD_MACOS.md)
- **One-command flash slash command:** [`.claude/commands/flash-badge.md`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/.claude/commands/flash-badge.md)
- **Linker script (`ORIGIN = 0x2000`):** [`Firmware/Source/DC29/src/samd21g16b_flash.ld`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/Firmware/Source/DC29/src/samd21g16b_flash.ld)
- **The Makefile that bypasses the cproj:** [`Firmware/Source/DC29/Makefile`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/Firmware/Source/DC29/Makefile)
- **Validation notes (Windows side, for reference):** [`VALIDATION_NOTES.md`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/VALIDATION_NOTES.md)
- **Upstream DEF CON 29 badge firmware:** [`compukidmike/Defcon29`](https://github.com/compukidmike/Defcon29) — MK Factor, DC29 badge team.

---

*Published by **Mata Faca** — security research, education, and evangelism.
Engineer byline: **Dallan Wagner**. Source repository:
[`dallanwagz/Defcon29-mute-button`](https://github.com/dallanwagz/Defcon29-mute-button).*
