# SAFETY.md — photosensitive‑epilepsy hazard in `beat-strobe`

> **TL;DR.** The `beat-strobe` bridge in this fork fires rapid (~100 Hz
> at peak), high‑contrast flashing light on detected audio beats. This
> can trigger seizures in people with photosensitive epilepsy (PSE).
> The bridge is **off by default** and refuses to start without an
> explicit per‑run opt‑in. Read this file before enabling it,
> recording it, or showing it to anyone else.

## Who this affects

Photosensitive epilepsy affects roughly 1 in 4,000 people overall, and
about 3% of people with epilepsy. Onset is typically between ages 7
and 19. The most provocative stimuli are:

- Flash rates between **3 Hz and 65 Hz** — peak risk around **15–25 Hz**.
- High contrast between light and dark frames.
- Saturated red flashes.
- Full‑field stimulation (close to the eyes, no peripheral relief).

The DC29 badge sits on a desk a foot or two from the user's face. Its
LEDs are bright, saturated, and four of them go on/off together when
the beat detector fires. That ticks every box on the PSE provocation
list — which is why the opt‑in exists.

## What the opt‑in does

`beat-strobe` checks `Config.allow_strobe` (see
[`dc29/config.py`](dc29/config.py)) before its main loop runs. If the
flag is false, the bridge logs a warning and parks itself — it never
sends a strobe frame to the badge.

Opt in **one** of these three ways:

1. **CLI flag** — `dc29 flow --allow-strobe` or `dc29 start --allow-strobe`.
   Per‑run opt‑in. Resets every time the process restarts.
2. **Config file** — add `allow_strobe = true` under `[bridges]` in
   `~/.config/dc29/config.toml`. Persistent opt‑in. You only do this
   if you've already decided you're comfortable with the hazard.
3. **TUI confirm modal** — toggle the bridge on in the Bridges & Inputs
   tab; the modal requires explicit confirmation before flipping the
   flag for the running session.

There is no "set it once and forget it" hidden default. The defaults
in `pyproject.toml` examples and the WebSerial UI all leave the
strobe off.

## Before you turn it on, ask:

- **Are you alone?** If anyone else is in line of sight of the badge
  — including roommates, kids, partners, pets that can stare at
  flashing light — get consent first or relocate the badge.
- **Are you recording?** Demo videos with `beat-strobe` active need a
  visible PSE warning in the first frames and in the description.
  Don't auto‑play, don't loop, don't embed without a warning. YouTube
  Shorts and TikTok in particular default to autoplay with no
  prerolled warning — be cautious.
- **Are you streaming?** Same rules, plus a chat command to lower the
  intensity or kill the bridge if a viewer asks. The bridge respects
  SIGTERM cleanly.
- **Are you tired, dehydrated, or post‑seizure?** If you have known
  PSE, don't use this bridge at all. Find another way to enjoy
  audio‑reactive lighting (the regular `audio` bridge runs at
  ~30 fps and animates smoothly without strobing).

## If someone has a seizure near the badge

- Pull the badge cable or call out for someone to do so. The LEDs go
  dark within a frame.
- Don't restrain the person. Don't put anything in their mouth. Time
  the seizure. Most resolve in under two minutes.
- If the seizure runs past five minutes, or another follows
  immediately, or the person doesn't wake up afterwards, call
  emergency services.
- After: log the event in writing, including the time, the bridge
  config in use, and what audio was playing. Send it to me at the
  contact in the repo so the safeguard can be tightened if needed.

## What this file is not

This is not a substitute for the WCAG 2.3.1 / WCAG 2.3.2 guidance on
flashing content, nor for the Harding test that broadcasters apply
before airing flashing imagery. If you're publishing badge content to
a wide audience, run a Harding pass over the recording too. This file
is the per‑user, per‑run safeguard the firmware and host bridge layer
implement directly.

## Reporting issues

If you find a way to fire `beat-strobe` without consent — a missed
opt‑in path, a bridge that ignores the flag, a race condition where
the strobe fires before the config is read — please report it
privately rather than as a public issue, so we can fix it before
anyone gets hurt.
