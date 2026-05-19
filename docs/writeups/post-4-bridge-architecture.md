---
title: 'Post 4 — The bridge architecture'
description: 'Python bridges, focus detection, Teams Local API, and a priority chain you can reason about.'
author: 'Dallan Wagner'
publisher: 'Mata Faca'
series: 'DC29 Badge Writeups'
post_number: 4
post_total: 5
status: 'placeholder'
---

# The bridge architecture

!!! abstract "Byline"

    **Author:** Dallan Wagner ·
    **Publisher:** [Mata Faca](https://github.com/dallanwagz/Defcon29-mute-button) ·
    **Series:** DC29 Badge Writeups, post 4 of 5

!!! warning "Placeholder"

    This is a slot in the DC29 writeup series. Content authoring is tracked
    separately and will replace this placeholder. The page exists so the
    site navigation, byline, and attribution pattern are in place ahead of
    publication.

## What this post will cover

- The hook-chain priority: Teams highest → focused web/native app → EEPROM
  keymap fallback. Why ordering matters and how reconciliation handles it.
- `BridgeManager.reconcile()` and cancel-aware bridge lifecycles.
- Focus polling on macOS via AppleScript + System Events, plus the TTL cache
  that exists because 15+ concurrent `osascript` calls flood System Events.
- The set-button-flash handoff: how a bridge tells firmware to stop animating
  so it can own the LEDs.

## How this post fits the series

[← Post 3](post-3-firmware-animation.md) · [Series index](index.md) · [Post 5 → HID threat model](post-5-threat-modeling.md)

---

*Published by Mata Faca — security research, education, and evangelism.
Engineer byline: Dallan Wagner.*
