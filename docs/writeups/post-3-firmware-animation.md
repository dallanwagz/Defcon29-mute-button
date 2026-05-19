---
title: 'Post 3 — Animation at the firmware level'
description: 'Non-blocking takeover loops on an SAMD21G16B, and why nothing slow lives on the press path.'
author: 'Dallan Wagner'
publisher: 'Mata Faca'
series: 'DC29 Badge Writeups'
post_number: 3
post_total: 5
status: 'placeholder'
---

# Animation at the firmware level

!!! abstract "Byline"

    **Author:** Dallan Wagner ·
    **Publisher:** [Mata Faca](https://github.com/dallanwagz/Defcon29-mute-button) ·
    **Series:** DC29 Badge Writeups, post 3 of 5

!!! warning "Placeholder"

    This is a slot in the DC29 writeup series. Content authoring is tracked
    separately and will replace this placeholder. The page exists so the
    site navigation, byline, and attribution pattern are in place ahead of
    publication.

## What this post will cover

- The shadow-resting-color pattern (`led_set_resting_color`) and why every
  animation primitive is non-blocking superloop, not a busy wait.
- The 13-byte atomic paint command and how it stays fast enough to push at
  ~600 fps before the firmware CDC reader saturates.
- The mute-state safety carve-out: why paint mode refuses to draw while
  a Teams meeting is active.
- What we keep in firmware vs. Python — and the constraint that nothing
  slow ever sits on the button-press path.

## How this post fits the series

[← Post 2](post-2-positional-color-system.md) · [Series index](index.md) · [Post 4 → Bridge architecture](post-4-bridge-architecture.md)

---

*Published by Mata Faca — security research, education, and evangelism.
Engineer byline: Dallan Wagner.*
