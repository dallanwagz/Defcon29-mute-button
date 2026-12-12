---
title: 'Post 4 — The bridge architecture'
description: 'How the Python side stays out of the user’s way — a small reconciler, a priority chain you can read in one screen, and a TTL cache that exists because we let it flood once.'
author: 'Dallan Wagner'
publisher: 'Mata Faca'
series: 'DC29 Badge Writeups'
post_number: 4
post_total: 5
status: 'draft'
---

# The bridge architecture

!!! abstract "Byline"

    **Author:** Dallan Wagner ·
    **Publisher:** [Mata Faca](https://github.com/dallanwagz/Defcon29-mute-button) ·
    **Series:** DC29 Badge Writeups, post 4 of 5

The four buttons on the front of the badge talk to fifteen-plus apps without
the user ever pressing a meta key or thinking about modes. Teams overrides
Slack. Slack overrides VS Code. VS Code overrides "no app in front." If you
unplug Teams entirely, the keys go back to whatever you typed into the
EEPROM. None of that is magic; it's a hundred lines of Python sitting on top
of a firmware that already knows how to mind its own business.

This post is the runtime side of that story — the bridge layer in
[`dc29/bridges/`](https://github.com/dallanwagz/Defcon29-mute-button/tree/b72a999/dc29/bridges).
A bridge is one small process that watches one thing in the world (a Teams
WebSocket, a focused app name, a beat in a stereo mix) and asks the badge
to behave accordingly. There are a lot of them. They all start and stop on
demand. They never argue about who owns a button, because they don't have
to — the chain decides.

The upstream hardware and firmware foundation is
[`compukidmike/Defcon29`](https://github.com/compukidmike/Defcon29) by MK
Factor (DEF CON 29 badge team); the bridge layer described here is fork
work in [`dallanwagz/Defcon29-mute-button`](https://github.com/dallanwagz/Defcon29-mute-button).

## What "a bridge" actually is

Every bridge is an asyncio task that owns a single
[`BridgePage`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/bridges/base.py)
— a name, four button labels, four LED colors, and a brand color for the
context-switch flash. While the bridge is running it has a button-handler
record registered on the
[`BadgeAPI`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/badge.py),
sitting in a priority-ordered list. When a press lands, the badge's USB
reader thread walks that list and gives the press to the first handler that
both *owns* the button and answers `True` to `should_handle(btn)`.

That's the whole shape:

```
                       press → reader thread
                              │
                              ▼
            ┌────────────────────────────────────────┐
            │   BadgeAPI._button_handlers (sorted)   │
            └────────────────────────────────────────┘
                              │
        ┌─────────────────────┼────────────────────────────┐
        │                     │                            │
   highest priority      …focused app…              lowest priority
        │                     │                            │
   ┌─────────┐         ┌──────────────┐            ┌────────────┐
   │ Teams   │   yes   │ VS Code page │    yes     │ Slack page │
   │ _in_mtg ├────────►│ _is_focused  ├──────────►│ (focus)    │
   └────┬────┘  no     └──────┬───────┘  no        └─────┬──────┘
        │                     │                          │
        ▼                     ▼                          ▼
   handle(btn)           handle(btn)                handle(btn)
        │                     │                          │
        ▼                     ▼                          ▼
   WebSocket            pynput keystroke           pynput / WS

      (if nothing claimed it — claimed = False)
                              │
                              ▼
             firmware EEPROM keymap fires the HID burst
```

Nothing in that diagram knows about anything else. Teams doesn't know
Slack is registered. Slack doesn't know the user enabled the audio
visualizer last Tuesday. The single point of coordination is the *order*
of the list, and the single rule for who wins is "first one whose
`should_handle` returns true."

The list lives at the bottom of `BadgeAPI._dispatch_rx`
([`badge.py#L1100-L1128`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/badge.py#L1100-L1128))
and is — deliberately — fifteen lines:

```python
with self._button_handlers_lock:
    handlers_snapshot = list(self._button_handlers)
claimed = False
for h in handlers_snapshot:
    if n in h.owned_buttons:
        try:
            if h.should_handle(n):
                h.handler(n, mod, kc)
                claimed = True
                break
        except Exception:
            log.exception("button handler %r raised", h.name)
if not claimed and self.on_button_press is not None:
    self.on_button_press(n, mod, kc)
```

A snapshot under a lock so registration churn during a press can't crash
the reader. A linear walk so I can read it in one breath. No state
machine, no chain-of-responsibility framework, no plugin manager. Fifteen
lines is the budget that buys a runtime I will still understand at
DEF CON 32.

## Priority is a manifest order

The hook list is `sort(key=h.priority, reverse=True)`. Priority is just an
integer. The integer comes from
[`BRIDGE_MANIFEST`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/bridges/manifest.py)
position times ten — generic focused apps first (lowest), then Slack, then
Outlook, then Teams (highest). The gap of ten exists so I can insert a new
bridge between two existing ones without re-sorting the world.

There is only one rule for that order and it's a comment in the file:

> *TeamsBridge wraps everything else because mute-state during a meeting
> must override any focused app's bindings.*

You can rearrange any other slot. You cannot put Teams below another
focus-aware bridge, because then "I tabbed over to VS Code mid-meeting"
will eat my Leave Call. That's not architecture; that's a UX decision
made once and enforced by integer comparison.

The full registry of focused-app pages lives in
[`dc29/bridges/registry.py`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/bridges/registry.py)
— one `PageDef` per app, each one a literal dictionary of `{button →
shortcut}`. Adding a new app is a `git diff` of one record and an entry
in `ALL_PAGES`. That's how we got to fifteen.

## `_should_handle_button` — the per-bridge gate

A bridge can be *running* without *intercepting*. That distinction is the
whole reason the chain stays sane.

`TeamsBridge._should_handle_button` is one line
([`teams.py#L195-L196`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/bridges/teams.py#L195-L196)):

```python
def _should_handle_button(self, btn: int) -> bool:
    return self._in_meeting
```

`FocusBridge._should_handle_button` is three
([`focus.py#L209-L213`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/bridges/focus.py#L209-L213)):

```python
def _should_handle_button(self, btn: int) -> bool:
    return (
        self._is_currently_focused
        and self._badge.state.mute_state == MuteState.NOT_IN_MEETING
    )
```

Read those out loud. Teams says "claim the press if I'm in a meeting."
Every focus bridge says "claim the press if my app is in front *and*
Teams isn't in a meeting." That second clause is the polite version of
"yield to Teams." It's not enforced by a coordinator; it's a self-imposed
veto each focus bridge keeps. Teams doesn't have to know anyone else
exists. Slack doesn't have to know Teams owns the chain. The protocol is
"check the badge's published mute state and stand down if a meeting is
live."

The chain stays correct because *every focus bridge agrees* on that
check, and because `_get_active_app()` answers fast enough that "my app
is focused" is current within ~350 ms.

## `BridgeManager.reconcile()` — diff, cancel, finally

Users toggle bridges in real time. The TUI has a checkbox per bridge.
The CLI has `--enable / --enable-all`. The web UI eventually wants the
same. The reconciler at
[`dc29/bridges/manager.py`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/bridges/manager.py)
is the part that makes that boring:

```python
def reconcile(self) -> tuple[list[str], list[str]]:
    wanted  = set(self._cfg.enabled_bridges)
    running = self.running
    to_stop  = sorted(running - wanted)
    to_start = sorted(wanted - running, key=_priority_for)
    for name in to_stop:  self._stop(name)
    for name in to_start: self._start(name)
    return to_start, to_stop
```

That's it. `Config.enabled_bridges` is the source of truth. The manager
diffs that against the live task dict and changes the delta. It is
idempotent: calling it twice with the same config is a no-op. The TUI
calls it on every checkbox toggle and never thinks about start/stop
semantics directly.

Stop is *cancel-and-walk-away*:

```python
def _stop(self, name: str) -> None:
    task = self._tasks.pop(name, None)
    if task and not task.done():
        task.cancel()
    # No await. The task's finally block does the cleanup.
```

`reconcile()` is synchronous. It does not wait for cleanup, because
cleanup is the bridge's job and it happens in the asyncio loop the next
time the cancelled coroutine gets scheduled. The shape every bridge
follows is the standard one
([`focus.py#L248-L320`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/bridges/focus.py#L248-L320)):

```python
async def run(self) -> None:
    self._install_button_hook()
    try:
        while True:
            ...                       # poll, dispatch, sleep
    finally:
        self._uninstall_button_hook()
        self._clear_page_leds()
        self._badge.set_current_page(None)
```

Cancellation surfaces as `CancelledError` inside the `while` body, which
unwinds through `finally`, which removes the handler from the chain and
turns off the LEDs the bridge owned. Two lines of cleanup that *always*
run, because `finally` always runs. The reconciler does not have to know
how to undo any specific bridge — it just has to cancel the task and
trust the contract.

Shutdown is the one place we *do* wait, because the serial port closes
right after and we need cleanup to finish first:

```python
async def stop_all(self) -> None:
    for name in list(self._tasks):
        self._stop(name)
    await asyncio.gather(*self._tasks.values(), return_exceptions=True)
```

Hot-toggle correctness in production reduces to: *every bridge clears
its own LEDs in `finally`*, and *the chain rebuilds itself when a new
handler registers*. There is no global teardown to forget, because there
is no global teardown.

## `set_button_flash(False)` — the LED handoff

The firmware has an animation it runs on every press: a fast white
takeover on the pressed LED to confirm "yes, I felt that." It's there
for the case where no host is connected at all and the user is staring
at the badge wondering if it's awake. It's perfect when EEPROM macros
are doing the work. It is a disaster when a bridge is mid-render — the
white flash overwrites the bridge's color and the user sees a glitch.

`set_button_flash(False)` is the bridge saying *I am taking the LEDs;
do not touch them on press.* Two bridges send it:

* **FocusBridge** on focus gain
  ([`focus.py#L273`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/bridges/focus.py#L273)):
  "this app is now in front, I own the four LEDs, don't flash them."
  On focus loss it sends `set_button_flash(True)` to give the firmware
  its animation back.
* **TeamsBridge** on meeting start
  ([`teams.py#L341`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/bridges/teams.py#L341)):
  same handoff; the mute LED is now mine and meaningful.

The carve-out we never break: *the mute LED on B4 always wins during a
meeting.* A focus bridge will refuse to repaint B4 if Teams reports an
active meeting, full stop. That isn't enforced by the firmware — the
firmware has no idea what Teams is. It's enforced by `_should_handle_button`
returning `False` on the focus bridges when `mute_state !=
NOT_IN_MEETING`, and by the focus bridge's run loop clearing its LEDs
when a meeting begins
([`focus.py#L310-L312`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/bridges/focus.py#L310-L312)).

One contract, two enforcement points, zero special-case wiring.

## `_get_active_app()` — the TTL cache exists because we let it flood once

Fifteen focus-aware bridges all want to know "is my app in front?" every
500 ms. On macOS that's done via:

```bash
osascript -e 'tell application "System Events"
                set frontApp to first process whose frontmost is true
                ...
              end tell'
```

Each bridge polls in its own `run_in_executor` so the subprocess call
doesn't block the asyncio loop. Without coordination, every poll cycle
fires fifteen-plus parallel `osascript` invocations. System Events is
a single-threaded AppleScript runtime; it does not enjoy that.

The symptom in the wild: the **Teams Local API handshake started
timing out at startup.** Teams pops the pairing dialog on first
connection and expects the handshake to complete inside a couple of
seconds. With fifteen `osascript` calls in flight, the host CPU spent
hundreds of milliseconds context-switching between throwaway subprocess
shells while `websockets` was trying to negotiate. The dialog would
appear and immediately time out. I lost an evening to that before I
realized the bridges were the cause and not Teams.

The fix is the shared TTL cache at the top of
[`focus.py#L49-L86`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/dc29/bridges/focus.py#L49-L86):

```python
_focus_lock = threading.Lock()
_focus_cache: tuple[str, str] = ("", "")
_focus_cache_at: float = 0.0
_FOCUS_CACHE_TTL: float = 0.35

def _get_active_app() -> tuple[str, str]:
    global _focus_cache, _focus_cache_at
    with _focus_lock:
        if time.monotonic() - _focus_cache_at < _FOCUS_CACHE_TTL:
            return _focus_cache
        ...
        result = _macos_active_app()  # or _windows_, _linux_
        _focus_cache = result
        _focus_cache_at = time.monotonic()
        return result
```

Module-level state. A `threading.Lock`. A 350 ms TTL. With this cache,
fifteen bridges polling at 500 ms collapse into roughly *two* `osascript`
calls per second, not thirty. Teams pairs on the first try.

The number 350 ms isn't precious. It just has to be less than
`POLL_INTERVAL=0.5` so the cache misses on at most one poll per cycle,
and large enough to absorb the dispatch jitter across fifteen tasks. If
you change `POLL_INTERVAL`, change the TTL.

This is one of the few places in the project where I leave a comment
that explains *why* a thing exists, because removing it looks safe and
isn't. The first line of the cache block says exactly that:

```python
# Shared TTL cache so concurrent FocusBridge polls share a single
# osascript call.  Without this, 15+ bridges hitting run_in_executor
# simultaneously flood System Events and all calls time out.
```

## Why HID and animation stay in firmware

This is the dividing line that everything else hangs off of:

* **The MCU owns what cannot afford a host round-trip.**
  Button debounce. The HID burst on a press. The white-takeover flash.
  Capacitive-touch slider integration. Sleep-mode dimming. Whatever
  needs to land within milliseconds and feel solid in the hand.

* **Python owns what makes the press *mean* something.**
  Which app is focused. Whether Teams is in a meeting. Whether the
  Slack huddle is muted. Which shortcut to emit for VS Code vs. Cursor.
  Whether to fire a buzzer on the next beat.

If we lifted animation into Python we would inherit asyncio jitter,
serial-link latency, host scheduling latency, and the user's mood about
what Teams is doing this afternoon — all on a thirteen-millimeter LED
the user is staring at. We tried it. It looks bad. The firmware paint
loop runs at hundreds of frames per second cap-bounded only by USB CDC
flow control; the Python path can't get within an order of magnitude.

If we pushed *semantics* into firmware we would have to teach a
thirty-two-kilobyte microcontroller how to be a Teams client, an
osascript runtime, and a focus poller. We tried zero millimeters of
that. The MCU can barely afford to be polite about its own RAM.

So: HID and animation live in firmware. Semantics live in Python.
The bridge layer is the seam between them, and the chain is the
protocol that keeps the seam from leaking. When you press B4 during a
meeting and the mute LED flips red, every part of that response touches
exactly the system that's good at it:

1. **MCU**: debounce → `EVT_BUTTON` → CDC.
2. **Python**: `_dispatch_rx` walks the chain → TeamsBridge claims (it's
   the highest priority handler that owns B4 and `_in_meeting` is true)
   → enqueues a `toggle-mute` action → WebSocket → Teams flips state →
   reply on the WebSocket → `set_mute_state(MUTED)` → CDC.
3. **MCU**: paint B4 red at full intensity (the mute-state path bypasses
   brightness; this LED is meaningful).

Nine boxes. Each one does the thing it's good at. The bridge is the
only one in the middle.

## How to disable or unwind the capability

The bridge layer can drive HID keystrokes (via `pynput`) and watch which
app is in front (via `osascript` / win32 / `xdotool`). If either of
those is more capability than you want active right now, the project
has explicit off-switches — no firmware reflash required:

* **Run the badge with zero bridges.** `dc29 start` with no `--enable`
  flags and an empty `[bridges] enabled = []` in
  `~/.config/dc29/config.toml` leaves the badge on its EEPROM keymaps
  only. No Python process is listening to button events; no focus poll
  is running.
* **Disable a single bridge live.** Open the TUI Bridges tab and
  uncheck it, or PATCH the config and call `reconcile()` from a
  script. The bridge's task is cancelled; the `finally` block clears
  its LEDs and removes its handler from the chain. Tested
  documentation pattern in
  [`docs/developer/api-reference.md`](https://github.com/dallanwagz/Defcon29-mute-button/blob/b72a999/docs/developer/api-reference.md).
* **Revoke pynput Accessibility on macOS.** Bridges that emit
  keystrokes use `pynput`, which requires macOS Accessibility
  permission. Revoking it in *System Settings → Privacy & Security →
  Accessibility* stops any future HID emission from the Python side
  without uninstalling anything. EEPROM keymaps in firmware are
  unaffected by that revoke — they emit HID via the badge's own USB
  HID interface, which is a separate decision (covered in
  [Post 5](post-5-threat-modeling.md)).
* **Unplug.** The badge is bus-powered. Removing USB cuts the only
  path back to the host; the Python process exits on the next read
  attempt and there is nothing left to undo.

The fact that *every* off-switch above is one user action and zero
config files is the whole point — the runtime is opt-in, hot-toggleable,
and reversible. None of the bridge code has to know about any of those
off-switches; they fall out of cancellation + the `finally` contract.

## What I'd build the same way next time

* **Linear priority instead of a graph.** Manifest order ×
  `_PRIORITY_STEP`. Easy to read, easy to insert into, easy to debug
  with a print.
* **Self-imposed vetoes via `should_handle`.** No coordinator. Every
  bridge enforces its own "stand down" condition. Adding a new tier
  (say, "do not intercept while screen recording") would be one line
  in each affected bridge, not a refactor.
* **`finally` is the contract.** If you cancel the task, the bridge
  cleans up. There is no `stop()` method. There is no "graceful
  shutdown" code path different from "we crashed and got cancelled."
  They're the same path.
* **A module-level cache with a written reason.** The cache exists for
  a story. The story is in the comment. The comment is two sentences.
* **The reconciler is sync and tiny.** A diff. Two for-loops. If it
  ever becomes too clever to fit on one screen, I will know to be
  worried.

The bridge layer does not feel architectural in the heavy sense. It
feels like a Python file you can drop a new app into in five minutes,
which is exactly what it should feel like — because the architectural
weight is in firmware where it belongs.

## What I did not test

* **Windows host end-to-end.** The `_windows_active_app()` path is
  exercised in unit tests with a mocked `ctypes` boundary, and the
  cache + handoff logic is platform-independent. I have not driven a
  full Teams meeting through a Windows host with all bridges enabled
  and the cache TTL stressed.
* **Linux host.** `_linux_active_app()` requires `xdotool` and has
  smoke coverage only. Wayland sessions are untested entirely.
* **Teams Free / Personal edge cases.** The Teams Local API responses
  shipped here are validated against work-tenant Teams; consumer Teams
  was not in scope.

[← Post 3 — Firmware animation](post-3-firmware-animation.md) · [Series index](index.md) · [Post 5 → HID threat model](post-5-threat-modeling.md)

---

*Published by Mata Faca — security research, education, and evangelism.
Engineer byline: Dallan Wagner.*
