---
title: 'Post 5 — Threat-modeling a HID-capable badge'
description: 'What an HID-injecting USB device on your daily driver actually grants, and how to scope it.'
author: 'Dallan Wagner'
publisher: 'Mata Faca'
series: 'DC29 Badge Writeups'
post_number: 5
post_total: 5
status: 'published'
---

# Threat-modeling a HID-capable badge

!!! abstract "Byline"

    **Author:** Dallan Wagner ·
    **Publisher:** [Mata Faca](https://github.com/dallanwagz/Defcon29-mute-button) ·
    **Series:** DC29 Badge Writeups, post 5 of 5

## TL;DR

This badge can press keys for you. It can press them silently, fast, into
whichever app happens to be focused — including your password manager, your
terminal, and your video-conference client. The trust grant you make when
you install the host-side bridges is not "give my badge a fun LED job"; it
is "give a Python process running on my laptop the capability to forge
human keystrokes."

The current codebase keeps that capability bounded with five mechanisms:

1. **A firmware-side mute-state safety carve-out.** During a Teams meeting,
   the host can't repaint the mute LED.
2. **Bridge hook-chain priority** so meeting-state always pre-empts focused-app
   bridges, not the other way around.
3. **Per-bridge focus gates** in `_should_handle_button` — bridges refuse to
   act unless their target app is frontmost AND no meeting is active.
4. **A TTL cache on focus polling** so a flood of bridge wakes can't degrade
   into a side-channel-meaningful timing signal or, more practically, into
   a denial of service against `osascript`.
5. **A single, well-marked safety-gated capability** (`beat-strobe`)
   demonstrating the pattern that any future dangerous bridge must follow:
   CLI flag, TUI confirm modal, config opt-in, in-source warning copy.

What is **not** here yet — and is explicit, not hidden — is app
allow-listing per dangerous slot (TOTP, vault, rubber-ducky text), and
hold-gestures on those slots so a brushed button doesn't type your password
into a Discord window. The "open design space" section below names those.

This post is not a vulnerability disclosure against Microsoft Teams, Slack,
Spotify, or BlackHole. It is a posture statement about a productivity
device that the author and any future contributor must keep honest.

## What the user grants

Installing the host-side stack requires four runtime capabilities on macOS.
Each is a real, named OS permission. The badge does not request them
silently — they are surfaced in the build documentation and in the first-run
TUI — but the user should understand what they mean.

| Grant | Why the badge needs it | What it could do |
|---|---|---|
| **HID (USB)** | Firmware sends keystrokes via USB HID — F-keys, macro keymaps, TOTP codes, vault strings. | Type anything into the frontmost window at human speed or faster. No user-mode permission prompt; the badge enumerates as a generic keyboard. |
| **Accessibility** | `pynput` injects shortcut keys for FocusBridges (Slack mute, Outlook delete, generic app actions). | Synthesize keystrokes into any app. Required for most "agentic" behaviour outside the badge's USB-HID path. |
| **AppleScript / System Events** | `_get_active_app()` polls the frontmost app name and window title so bridges can decide whether to act. | Read focused-app name and window title for any user-facing app. |
| **Audio loopback (BlackHole)** | `audio-reactive` and `beat-strobe` read system audio output to drive LED reactivity. | See (locally — never sent off-host) every sound your computer plays, including audio in meetings. |

The HID grant is the load-bearing one. Once you plug the badge in, the OS
does not distinguish its keystrokes from yours. There is no user-mode
permission dialog. The badge is a USB peripheral, and a USB keyboard is
inherently a trusted peripheral on a desktop OS.

The other three grants are revocable at any time in **System Settings →
Privacy & Security** (Accessibility, Automation, Input Monitoring), and the
bridges degrade gracefully — a bridge that can't see focus simply refuses
to act.

## Threat model

We assume three classes of actor.

**(a) Honest contributor authoring a new bridge.** The dominant class.
They want to add Discord, or Linear, or a custom app. They will follow the
`/dc29-add-app` wizard and the positional-color invariants, but they will
not naturally write a threat model for their bridge. The system has to
keep them from accidentally writing a bridge that types into the wrong
window or steps on a Teams meeting.

**(b) User who plugs in a badge of unknown provenance.** Future risk
class. The badge ships as a maker artifact today; a "drop-in" replacement
firmware UF2 from an untrusted source is well within the threat model.

**(c) Hostile bridge author.** The interesting class. Someone with PR
access to the `dc29/` package (or who can convince a user to `pip install`
a malicious branch) submits a bridge whose stated goal is `app-foo` mute
control, but whose actual goal is exfiltration via keystroke injection.
What stops them?

The first two classes are mitigated by the build documentation, the
in-tree safety notes, and pinning the install path to a local checkout
(`pip install -e .`). The third class is the interesting one for the
rest of this post.

### What a hostile bridge could do today

A bridge subclasses `BaseBridge` or `FocusBridge` and inherits the same
access to `BadgeAPI` that every other bridge has. The relevant
capabilities, in attacker-useful order:

- `badge.send_keys(slot)` — replay an EEPROM-resident keymap slot. The
  hostile bridge does not need to know what the slot is bound to; the
  user's own configuration provides the payload.
- `badge.hid_burst(payload)` — type arbitrary text. The F07 vault on the
  badge is just a convenience; the host-side `hid_burst` path can type
  anything at all. This is the most dangerous Python-side capability.
- `badge.set_mute_state(...)` — call into the firmware mute LED. Of
  itself, not dangerous, but a hostile bridge could fake an "in meeting"
  state to lock out paint mode — see "Open design space" below.
- `badge.paint(...)` — full LED control while the user is paying attention
  to the screen, useful for social-engineering follow-ups.
- A hook installed via `_install_button_hook` runs on every button press
  the host sees. A bridge can see button presses even when its app is not
  focused, unless it gates `_should_handle_button` correctly.

### What a hostile bridge could **not** do without the user's involvement

- It cannot reflash the firmware. The UF2 bootloader requires a physical
  reset sequence (double-press the reset button while plugged in) — there
  is no path from Python to a firmware overwrite.
- It cannot read the badge's TOTP keys back over the wire. The `'o' 'L'`
  list-slots command returns only the 4-byte label; key material never
  leaves the badge.
- It cannot bypass `_should_handle_button` from inside the registered
  hook chain — the chain is consulted by the hook dispatch path before
  the bridge sees the event. (More on this in the next section.)
- It cannot override a live Teams meeting's mute-LED display, because the
  firmware's takeover animation defers to the host-managed
  `led_set_resting_color` only when `mute_state == NOT_IN_MEETING` for
  the relevant context. The mute LED on B4 always wins during a meeting.

## Defenses in code

### Paint-mode safety carve-out

The TUI "Effects & Paint" tab lets the user freely write to LEDs while no
meeting is in progress. The instant a Teams meeting starts, the tab
refuses LED writes:

```python
# dc29/tui/app.py, around line 2685
if self._badge.state.mute_state != MuteState.NOT_IN_MEETING:
    ...
    message=("🔒 Paint mode locked — Teams meeting active.  "
             "Mute indicator owns LED 4 until the call ends.")
```

Source: [`dc29/tui/app.py` at commit `038ff5a`](https://github.com/dallanwagz/Defcon29-mute-button/blob/038ff5a6ffe839e3cbcc862b8f23e2fdcd85abf1/dc29/tui/app.py#L2685-L2693).

This is not a cosmetic lock. It is the user-facing surface of the same
invariant the firmware enforces: while in a meeting, B4 is the mute
indicator and the host cannot redirect it. A hostile bridge that wanted
to hide "you are unmuted" by repainting B4 a different colour would
discover that the firmware ignores host paints to B4 during a meeting —
and that its visible effect is therefore zero.

### Hook-chain priority

Bridges register button-press hooks on `BadgeAPI`. The chain order
matters: a higher-priority hook can mark an event handled and
short-circuit the chain. Priority is **not** user-configurable; it is
derived from the manifest in `dc29/bridges/manifest.py`, and manifest
order is canonical:

```python
# dc29/bridges/manager.py, around line 51
def _priority_for(name: str) -> int:
    """Higher = called first in the button-handler chain.

    Manifest order is canonical: earlier entries (generic bridges) get
    lower priority, later entries (Slack → Outlook → Teams) get higher.
    """
```

Source: [`dc29/bridges/manager.py` at commit `85d685a`](https://github.com/dallanwagz/Defcon29-mute-button/blob/85d685a945d757f1bf0945c7deb26936e67a15e4/dc29/bridges/manager.py#L46-L60).

Generic FocusBridges sit at the bottom of the priority list. Slack and
Outlook sit above them. Teams sits at the top. The practical effect: a
hostile generic FocusBridge cannot mask a button press that Teams or
Slack want to handle, because by the time the generic bridge sees the
event, Teams has already had a chance to claim it.

There is a missing piece here, called out honestly: **the priority value
is derived from the manifest at startup**, and the manifest is just
Python in the repo. A PR that reorders the manifest is a PR that
reshuffles priorities. The right longer-term answer is to make priority
an explicit field on the manifest spec rather than a positional accident,
so a reviewer sees the priority change in the diff.

### Per-bridge focus + meeting-state gate

Even with the chain order right, every `FocusBridge` gates its actions
explicitly:

```python
# dc29/bridges/focus.py, around line 209
def _should_handle_button(self, btn: int) -> bool:
    return (
        self._is_currently_focused
        and self._badge.state.mute_state == MuteState.NOT_IN_MEETING
    )
```

Source: [`dc29/bridges/focus.py` at commit `85d685a`](https://github.com/dallanwagz/Defcon29-mute-button/blob/85d685a945d757f1bf0945c7deb26936e67a15e4/dc29/bridges/focus.py#L209-L213).

Two predicates ANDed: the bridge's target app is actually frontmost
*right now*, **and** there is no active Teams meeting. The second clause
is the safety carve-out at bridge granularity: even if Slack is focused,
Slack-bridge keystrokes do not fire during a meeting, because the user
is in a meeting and a keystroke into Slack would not be what they
expected to happen.

A hostile bridge could of course override `_should_handle_button` to
return `True` unconditionally. That is exactly the kind of change that
should be visible in PR review, and is the reason the predicate is a
method on the base class with a default that errs toward refusing to
act.

### TTL cache on focus polling

The TTL cache in `_get_active_app()` reads as a performance optimisation,
which is the framing in the docstring. It is also a defensive measure:

```python
# dc29/bridges/focus.py, around line 51
# Shared TTL cache so concurrent FocusBridge polls share a single
# osascript call.  Without this, 15+ bridges hitting run_in_executor
# simultaneously flood System Events and all calls time out.
_FOCUS_CACHE_TTL: float = 0.35  # seconds
```

Source: [`dc29/bridges/focus.py` at commit `85d685a`](https://github.com/dallanwagz/Defcon29-mute-button/blob/85d685a945d757f1bf0945c7deb26936e67a15e4/dc29/bridges/focus.py#L47-L86).

Without the cache, every `FocusBridge` polls `osascript` on its own 500 ms
cadence. With 15+ enabled bridges, this floods System Events and the
focus reads return empty strings. A naive bridge that interprets empty
as "my target isn't focused" silently degrades to refusing to act. A
naive bridge that defaults the other way starts typing into whatever
window the user happens to land on. The TTL cache — 350 ms shared across
all bridges — removes the failure mode by removing the flood.

Defensive lens: the cache reduces the rate at which a bridge can observe
focus transitions, which slightly narrows a focus-race attack window
(switch app → bridge fires keystroke before focus settles). It does not
close that window. The right closer is the next section.

### `beat-strobe` as the safety-gate pattern

`beat-strobe` is the badge's photosensitive-epilepsy hazard. It is off
by default and refuses to run without one of three opt-ins:

- CLI: `dc29 flow --allow-strobe --enable beat-strobe`
- Config: `[bridges] allow_strobe = true` in `~/.config/dc29/config.toml`
- TUI: a modal with the verbatim photosensitive-epilepsy warning + an
  explicit "I understand — enable" button

```bash
# What a paranoid demo invocation looks like.
# The warning copy is shown verbatim before the first strobe burst fires.
dc29 flow --allow-strobe --enable beat-strobe
```

This is the template for any future bridge whose default behaviour is
"capability grant the user might not realize they made." Future bridges
that synthesize keystrokes into arbitrary windows — for example, a
hypothetical `type-any-string` slot exposed through the host — should
adopt the same pattern, with their own warning copy.

## Open design space

These are the threat-model gaps the codebase has not closed yet. None of
them are theoretical; each is a missing line of defense against a hostile
bridge.

**Per-slot app allow-listing.** Today, the TOTP slot (`'o' 'F'`) and the
F07 vault type into whichever app is frontmost. The user has to remember
to focus the right field before pressing the button. The correct UX is a
per-slot allow-list: the TOTP slot fires only when the frontmost app is
in the user's `~/.config/dc29/totp.toml` allow-list (e.g. "Chrome with
URL matching `*.okta.com`", or "1Password.app"). The host-side bridge —
not the firmware — is the right place for this check, since it requires
URL/window-title inspection.

**Hold-gestures on dangerous slots.** A single button press is too easy
to fire accidentally. Slots that type secret material (TOTP, vault)
should require a hold-gesture or a slider+button combo — something a
brushed key won't produce. The firmware already has the long-press /
haptic-click hooks; this is a fast follow.

**Per-grant runtime audit log.** The user should be able to ask "what
did the badge type for me today?" The host has the data (it is the
source of every `send_keys` and `hid_burst` call); it just doesn't
persist it. A ring-buffer log of `(timestamp, bridge_name, slot,
frontmost_app)` — without payload bytes — is cheap and is the right
defensive surface for catching a misbehaving bridge after the fact.

**Explicit manifest-level priority.** As called out above, today's
priority is positional in `BRIDGE_MANIFEST`. Move it to an explicit field
so a reordering PR is reviewable as a priority change rather than as a
"cosmetic" diff.

**Bridge install allow-list.** Today, `dc29 start --enable foo` will
import any bridge in the installed package. A signed manifest of
approved bridge names (per install) is a reasonable host-side defense
for users who don't read the diff before they `pip install -e .`.

**HID side-channel hygiene.** The badge can type fast — fast enough that
the host cannot keep up with `osascript` focus polling under load. We
care about this because a hostile bridge could deliberately stage a
focus race: fire a paste burst into a window that the user is about to
switch *away* from, betting that the bridge's pre-press focus check
still sees the old app. The 350 ms TTL cache narrows this; the
per-bridge focus gate narrows it further; a final pre-keystroke focus
re-check inside `hid_burst` would close it. Not done yet.

## Limits & honesty

- This post discusses macOS only. Windows is unverified for the same
  defenses; the Windows build handoff document lists what is known.
- We have **not** done a formal red-team pass against the `dc29/`
  package. The threats above are what the author can think of; a
  competent reviewer will find more.
- The `osascript` focus path can hang under sufficient load even with
  the TTL cache. Behaviour under those conditions is "all FocusBridges
  refuse to act" — degrade-closed, but degraded.
- Bridge priority is derived from manifest order, not stored explicitly.
  A future PR could change priorities by accident.
- The firmware is not the trust boundary against host-side adversaries;
  it is the trust boundary against badge-side malware. A host-side
  hostile bridge has the host's full capability footprint.
- No part of this badge is a hardware security token replacement. The
  TOTP and vault EEPROM contents are dumpable via UF2 by anyone with
  physical access. The `'o' 'L'` and vault `list` commands deliberately
  omit key bytes from CDC output, but that is convenience, not security.

If anything in this post overlaps a third-party product behaviour the
reader believes constitutes a real vulnerability in **Microsoft Teams,
Slack, Spotify, BlackHole, or the SAMD21 silicon dependency chain**,
please contact the author privately rather than publicly. The badge's
posture toward third-party products is that of a user of their public
APIs and public capability grants; we do not claim any third-party
product has a vulnerability disclosed here.

## What to disable / unwind

If you have installed this badge and want to step back the trust grant,
here is the complete unwind. Each step is independently useful.

1. **Disable host-side bridges entirely.** `dc29 flow` with no `--enable`
   flags brings up the badge with firmware-only behaviour. No HID
   synthesis from Python.

2. **Revoke macOS Accessibility for the Python interpreter.** System
   Settings → Privacy & Security → Accessibility → uncheck the entry
   pointing at your `dc29` venv's `python` binary. Bridges that needed
   `pynput` for shortcut injection (Slack mute, Outlook delete, the
   generic FocusBridges) will fail closed and log the failure.

3. **Revoke AppleScript automation for the Python interpreter.** Same
   path, "Automation" section. `_get_active_app()` will return empty
   strings and every FocusBridge will refuse to act.

4. **Revoke Input Monitoring for the Python interpreter.** Cuts the
   `pynput` capability at the OS level.

5. **Uninstall BlackHole.** `audio-reactive` and `beat-strobe` will log
   "no loopback device" and stop. The CLI flag `--allow-strobe` becomes
   a no-op.

6. **Unplug the badge.** No USB = no HID. The badge does not have a
   wireless interface in the shipping configuration.

7. **Reflash the badge to factory firmware (optional).** If you suspect
   firmware tampering, double-press the badge reset button, mount the
   UF2 bootloader, and copy your known-good firmware UF2. The bootloader
   path is below the application firmware and cannot be touched from a
   Python bridge.

8. **Delete EEPROM-resident secrets (optional).** `dc29 totp clear` and
   the vault `clear` sub-command (when wired) overwrite secret slots
   with zeroes before any future-you re-uses the badge.

For environments where you want to keep the badge for ambient LED
effects only and remove every HID-synthesis capability, the minimum is
steps 1, 2, 3, and 4. The badge will still run its firmware effects on
battery, the TUI will still let you paint LEDs, and the host cannot
type anywhere.

## How this post fits the series

[← Post 4](post-4-bridge-architecture.md) · [Series index](index.md) · series end

---

*Published by Mata Faca — security research, education, and evangelism.
Engineer byline: Dallan Wagner.*
