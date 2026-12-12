---
title: 'DC29 Badge Writeups'
description: 'How a DEF CON 29 badge became a four-button productivity keypad — series index.'
author: 'Dallan Wagner'
publisher: 'Mata Faca'
---

# DC29 Badge Writeups

A five-part series on turning the DEF CON 29 badge into a useful, day-to-day
macro keypad — firmware-first animation, a positional-color UX, a bridge
runtime that follows the focused app, and an honest look at the HID-capable
threat model.

!!! info "About this site"

    - **Publisher:** [Mata Faca](https://github.com/dallanwagz/Defcon29-mute-button) — security research, education, and evangelism.
    - **Engineer byline:** Dallan Wagner.
    - **Upstream hardware/firmware:** [`compukidmike/Defcon29`](https://github.com/compukidmike/Defcon29) by MK Factor (DEF CON 29 badge team).
    - **Source for this fork:** [`dallanwagz/Defcon29-mute-button`](https://github.com/dallanwagz/Defcon29-mute-button).
    - **Companion config UI:** [WebSerial config](../dc29-config/) — Chrome/Edge only.

## The series

1. **[Turning a DEF CON 29 badge into a four-button keypad](post-1-four-button-keypad.md)** — the why, the wiring, and the first useful press.
2. **[The positional color system](post-2-positional-color-system.md)** — B1 green, B2 cool blue, B3 amber, B4 warm red, and why it sticks across 15+ apps.
3. **[Animation at the firmware level](post-3-firmware-animation.md)** — non-blocking takeover loops on an SAMD21G16B, and why nothing slow lives on the press path.
4. **[The bridge architecture](post-4-bridge-architecture.md)** — Python bridges, focus detection, Teams Local API, and a priority chain you can reason about.
5. **[Threat-modeling a HID-capable badge](post-5-threat-modeling.md)** — what an HID-injecting USB device on your daily driver actually grants, and how to scope it.

## How to read this

Posts are written to stand alone. If you're skimming, start with
[Post 1](post-1-four-button-keypad.md) for context and jump to whichever
depth interests you. Code samples link directly to the repository — every
command in these writeups is the command we actually ran.

---

*Published by Mata Faca · Engineer byline: Dallan Wagner.*
