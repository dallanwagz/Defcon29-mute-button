---
title: 'Post 5 — Threat-modeling a HID-capable badge'
description: 'What an HID-injecting USB device on your daily driver actually grants, and how to scope it.'
author: 'Dallan Wagner'
publisher: 'Mata Faca'
series: 'DC29 Badge Writeups'
post_number: 5
post_total: 5
status: 'placeholder'
---

# Threat-modeling a HID-capable badge

!!! abstract "Byline"

    **Author:** Dallan Wagner ·
    **Publisher:** [Mata Faca](https://github.com/dallanwagz/Defcon29-mute-button) ·
    **Series:** DC29 Badge Writeups, post 5 of 5

!!! warning "Placeholder"

    This is a slot in the DC29 writeup series. Content authoring is tracked
    separately and will replace this placeholder. The page exists so the
    site navigation, byline, and attribution pattern are in place ahead of
    publication.

## What this post will cover

- The capability surface: USB CDC + HID on a daily driver, what that grants,
  and what an attacker who already had physical access could do with it.
- The bridge runtime as a permissions boundary — and why HID injection from
  Python is a capability grant that should be audited per app.
- Defensive counterpart: how to disable, unplug, or strip the HID interface
  if you want the productivity gains without the keystroke-injection vector.
- What this implies for any community-badge mod that ships a HID descriptor.

## How this post fits the series

[← Post 4](post-4-bridge-architecture.md) · [Series index](index.md) · series end

---

*Published by Mata Faca — security research, education, and evangelism.
Engineer byline: Dallan Wagner.*
