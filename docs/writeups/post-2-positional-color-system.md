---
title: 'The positional color system'
description: 'Why a hacked DEF CON 29 badge driving 15+ apps picks the same four colors in the same four positions — and what that consistency costs.'
author: 'Dallan Wagner'
publisher: 'Mata Faca'
---

# The positional color system

> Post 2 of 5 — Mata Faca · *engineer byline: Dallan Wagner*

## The shape of the problem

The badge gives you four physical buttons in a 2×2 grid, each with an RGB
LED behind it. The bridge layer routes button presses to whichever app you
have in focus — VS Code one second, Jira the next, Teams the second after
that. The full registry today is fifteen pages: VS Code, Cursor, Word,
Excel, Jira, Confluence, GitHub, SharePoint, ChatGPT, Claude, Chrome, plus
the three premium bridges (Teams, Slack, Outlook).

So the question is: when the focused app changes, **what do the four LEDs
mean?**

There are two reasonable answers, and they are mutually exclusive.

### Option B — per-app semantic optimization

Pick the four most important shortcuts for each app, label them, then color
each LED to match what that action *means*: red for destructive, green for
"send", blue for "open inspector", and so on, **per app**. Each page is
internally consistent. Across apps, the LEDs reshuffle.

Pros: every page looks correct on its own; you never have to defend a
slightly-wrong color choice.

Cons: every app is a fresh visual cognitive load. You have to look at the
keypad before you press, every time, forever. The badge becomes a colorful
label, not a reflex.

### Option A — strict positional invariant

Pick four positions, pick four color families, and **glue them together
forever**. Every page, every app, every context — the same four colors in
the same four spots. Some semantic fits will be imperfect. That's the
price.

Pros: after a week, you stop looking. Your hand learns. The badge becomes
a peripheral, not a screen.

Cons: you have to defend "Cursor's AI-chat lives on the green button
because green is top-left, even though AI-chat isn't really a *create*
action."

---

## What we picked

> "let's go Option A — Enforce strict positional semantics (safety first).
> Muscle memory value is worth the imperfect semantic fit."

Option A. Always. The user said it in the first session and it has not
wavered since.

```
                ┌────────────────┐  ┌────────────────┐
                │       B1       │  │       B2       │
                │    🟢 GREEN    │  │  🔵 COOL BLUE  │
                │                │  │                │
                │  create / save │  │  status /      │
                │  confirm /     │  │  visibility /  │
                │  generate      │  │  toggle /      │
                │                │  │  communicate   │
                ├────────────────┤  ├────────────────┤
                │       B3       │  │       B4       │
                │   🟡 AMBER     │  │  🔴 WARM RED   │
                │                │  │                │
                │  navigate /    │  │  destructive / │
                │  find /        │  │  exit / undo / │
                │  search / jump │  │  delete / close│
                └────────────────┘  └────────────────┘
                       ▲                    ▲
                       │                    │
                       │            "always in the bottom right"
                       │                  (since 2026-05-01)
                       │
                  The four-position, four-color promise.
```

The exact RGB values live in [`dc29/bridges/colors.py`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/dc29/bridges/colors.py):

```python
POSITION_ACTIVE = {
    1: (0,   175,  50),   # green       — top-left
    2: (0,    80, 220),   # cool blue   — top-right
    3: (200, 140,  0),    # amber       — bottom-left
    4: (220,  35,  0),    # warm red    — bottom-right
}
```

The dim variants (~15% brightness, same hue family) are used for "off but
aware" states — for example, a page is loaded but the bridge isn't holding
that key down right now.

---

## The 2026-05-01 swap: red goes to the bottom-right

The first version of the positional system put **red in the top-left** (B1)
and green in the bottom-right (B4). That layout shipped, ran for a session,
and then got a single sentence of feedback that ended the discussion:

> "i want the red button to always be in the bottom right."

The reasoning is pre-verbal. Red is the danger zone. The danger zone is the
last button you reach. The button you reach last is bottom-right. So red
goes bottom-right. Done.

The swap was small and mechanical, but it touched a lot of files:

- `POSITION_ACTIVE` and `POSITION_DIM` in `colors.py`: indexes 1 ↔ 4
  swapped.
- All 15 `PageDef` entries in [`dc29/bridges/registry.py`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/dc29/bridges/registry.py):
  `button_actions[1]` swapped with `button_actions[4]`. The "save" action
  moved from B4 to B1; "close-tab" / "cancel" / "escape" moved from B1 to
  B4.
- The Outlook delete bridge's breathe-pulse animation got rewritten to
  sweep LEDs **1–3** (instead of 2–4) when delete is held on B4, since the
  pulse should chase *away from* the destructive button, not toward it.
- Teams toggle-mute and Slack huddle-mute on B4 went from "the only
  sanctioned positional violation" (mute-state-red on a green slot) to
  *naturally aligned*: the mute LED is now red on the red slot, no
  exception needed.

That last one is the quiet win of the swap. Pre-swap, B4 was the *only*
LED in the whole system the firmware was forbidden from animating — it was
hard-reserved for mute state. Post-swap, the mute-state LED moved onto the
position whose resting color was *already red*, so reserving it stopped
being a special case. We deleted "LED 4 reserved" language from every
doc, the firmware refactored to animate all four LEDs equally, and bridges
that need exclusive B4 control now suspend the effect via
`set_effect_mode(0)` on engagement and restore on release.

One rule got cleaner. One firmware special case disappeared. One sentence
of user feedback.

---

## Author-time enforcement: `/dc29-add-app`

Rules that depend on memory get violated. The positional invariant is
enforced *at author time* by a Claude Code skill called
[`/dc29-add-app`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/.claude/skills/dc29-add-app/SKILL.md).
It's the only sanctioned path for adding a new app to the registry.

The skill is a wizard. You invoke it with `/dc29-add-app <name>` and it:

1. Reads `colors.py`, `registry.py`, and `generic.py` so its proposal
   matches the current schema.
2. Classifies the app — native process or browser-tab web app — which
   determines `match_window_title` and registry-list placement.
3. Researches the eight-to-ten most common shortcuts for the app.
4. **For each positional slot, picks the closest fit from the right
   semantic family** — not the best shortcut overall, the best shortcut
   *for that slot's color*.
5. Picks a brand color for the focus-flash animation, avoiding known
   anti-patterns (pure white flashes invisible; near-black doesn't flash
   at all).
6. Proposes a `match_names` substring set that's specific enough not to
   collide with other pages.
7. Computes the correct insertion index in `ALL_PAGES` — generic browser
   first, web apps next, native apps last; more-general before
   more-specific within each tier — so hook-chain priority is right.
8. Shows you the proposed `PageDef` for approval.
9. **Only after explicit yes**, writes the `PageDef` block into
   `registry.py` and inserts it into `ALL_PAGES` at the right index.

The skill's prompt has the positional table inlined and a hard-coded
instruction: *"Never swap slots to make semantics 'cleaner'."* When the
LLM running the wizard inevitably tries to negotiate — "B4 should be
'submit' here because submit is the most important action in ChatGPT" —
the rule pushes back.

The skill is the load-bearing piece. Without it, every new app would be a
fresh fight against the gradient pull toward "this app is different."

---

## Hard cases — when the rule strains

The positional invariant is a constraint, and constraints have costs.
Here are the cases where the system fits awkwardly. None of them justify
breaking the rule; they're documented so a future contributor doesn't
think they've found a clever exception.

### Cursor — "AI-chat" on green

```python
CURSOR.button_actions = {
    1: ai-chat       # green  — really? AI-chat is "create"?
    2: terminal      # blue   — visibility, fine
    3: quick-open    # amber  — navigate, fine
    4: close-tab     # red    — destructive, fine
}
```

AI-chat (`cmd+K`) is the marquee Cursor feature. Semantically it's a
"summon the AI" action, not a save-confirm-create. We put it on B1 (green)
anyway because that's the most prominent positional slot and Cursor
deserves its marquee feature there. The semantic stretch — "summoning the
AI is a kind of *generate*" — is acceptable. The muscle-memory cost of
moving Cursor's marquee action to a less-prominent slot would not be.

### Chrome — "reopen-tab" on amber

```python
CHROME.button_actions = {
    1: new-tab       # green  — create, fine
    2: refresh       # blue   — visibility-ish, weak fit
    3: reopen-tab    # amber  — navigate? jump-back-in-time, sure
    4: close-tab     # red    — destructive, fine
}
```

Reopen-closed-tab (`cmd+shift+T`) is a navigation action only if you
squint. It's really "undo my last destructive action." That semantic
belongs on B4 (red, destructive). But B4 already has close-tab, which is
*more* destructive, and reopen-tab feels much more like jumping somewhere
new than like a generic undo. So reopen lives on B3 (amber, navigate). The
fit is at maybe 70%.

### GitHub — "open-dev" on green

```python
GITHUB.button_actions = {
    1: open-dev      # green  — opens github.dev in a new tab
    2: switch-branch # blue   — visibility / status, fine
    3: file-finder   # amber  — navigate, fine
    4: close-dialog  # red    — destructive-ish, fine
}
```

The `.` shortcut opens the github.dev editor in a new tab. That's
arguably "create" (a new editing context) and arguably "navigate" (jump
to the editor view). We put it on green because it *creates* a new
in-browser editor, but a future contributor could legitimately argue it
belongs on amber. The positional rule means we have to commit to one
reading and stop relitigating it.

### Confluence — "watch-page" on blue

```python
CONFLUENCE.button_actions = {
    1: edit-page     # green  — "create" content, fine
    2: watch-page    # blue   — really a notification subscribe action
    3: find          # amber  — navigate, fine
    4: cancel        # red    — destructive (close dialog), fine
}
```

Watch-page is a one-shot toggle that subscribes you to notifications. It
lives on B2 because the blue slot is the closest thing to "communicate /
toggle visibility," and watch-page is a subscribe-toggle. Loose fit but
not wrong.

### Outlook — delete and its breathe-pulse exception

Delete in Outlook is the canonical destructive action and naturally lives
on B4 post-swap. The bridge replaces the resting B4 color
`(220, 35, 0)` with **pure red** `(220, 0, 0)` and runs a custom
breathe-pulse animation across LEDs 1–3 while the key is held. This is the
only sanctioned LED color deviation in the system, and it's there because
delete needs to *feel* more committed than a generic destructive action.
The pulse sweeps away from B4 specifically because the user is about to
press B4 — leading their eye through the action, not back at it.

### Teams and Slack — mute-state owns B4

When a Teams meeting is active, the firmware refuses to let any other
animation touch B4. The mute LED (red = muted, green = live) is the
single most important real-time piece of information the badge can convey
to its operator, and paint-mode / audio-reactive effects / context-flash
animations all stand down. Post-swap, the red mute slot is the *red
positional slot*, so this isn't an exception to the rule — it's the rule
operating at its strongest.

---

## What this costs

Honest accounting of the price paid:

- **A few semantic stretches per app** — see Cursor, Chrome, GitHub
  above. Roughly one slot per page is a "70% fit" rather than a "100%
  fit." Across the registry that's noise, but it's real.
- **The wizard is mandatory.** New apps have to go through `/dc29-add-app`
  or invariants slip. That's a tooling dependency on Claude Code, and an
  honest constraint for anyone forking this.
- **The "best shortcut for the app" sometimes loses to "best shortcut for
  the slot."** Some power-user shortcuts don't make it onto the badge
  because they don't have a positional home. The badge surfaces four
  actions; the next four most-useful actions per app remain
  keyboard-only.
- **One firmware special case (mute-state on B4) is retained for safety
  reasons.** Paint mode refuses to write LEDs while a Teams meeting is
  active. The mute indicator on B4 always wins during a meeting. This is
  intentional and load-bearing — see the bridge architecture writeup
  (post 4) for the full safety carve-out.

## What this buys

- **After a week, you stop reading the TUI and just press buttons.** Your
  hand learns. This is the entire point of the system.
- **Onboarding a new user is one paragraph.** "Green saves, blue toggles
  visibility, amber navigates, red destroys. Same on every app." That's
  the whole training.
- **The mute-state safety carve-out got cheaper after the swap.** It used
  to be "B4 is the only LED firmware never animates." Now it's "the red
  slot is the red slot." Same constraint, smaller surface.

---

## Adding a new app

If you're adding a new app to the registry, the path is:

```
/dc29-add-app <app-name>
```

The wizard will propose four positional actions, a brand color, a
`match_names` set, and the correct insertion index in `ALL_PAGES`. Approve
or push back per slot. The skill writes the `PageDef` and updates
`ALL_PAGES` only after you say yes.

Source for the skill:
[`.claude/skills/dc29-add-app/SKILL.md`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/.claude/skills/dc29-add-app/SKILL.md).
Read it before extending it — the in-prompt rules are why the system stays
consistent.

---

## Where this fits in the series

- **Post 1 — [Turning a DEF CON 29 badge into a four-button keypad](post-1-four-button-keypad.md):** the macOS firmware build path, the header trap, the linker-script distraction, GCC 15 + LTO.
- **Post 3 — [Animation at the firmware level](post-3-firmware-animation.md):** non-blocking superloop animation primitives, the 13-byte atomic paint command, and the mute-state safety carve-out.
- **Post 4 — [The bridge architecture](post-4-bridge-architecture.md):** focus detection, hook-chain priority, Teams Local API, reconcile().
- **Post 5 — [Threat-modeling a HID-capable badge](post-5-threat-modeling.md):** what an HID-injecting USB device on your daily driver actually grants, and what to do about it.

## References

- **Color definitions:** [`dc29/bridges/colors.py`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/dc29/bridges/colors.py)
- **Registry of all 15 pages:** [`dc29/bridges/registry.py`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/dc29/bridges/registry.py)
- **Author-time wizard:** [`.claude/skills/dc29-add-app/SKILL.md`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/.claude/skills/dc29-add-app/SKILL.md)
- **Generic `PageDef` / `ActionDef` schema:** [`dc29/bridges/generic.py`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/dc29/bridges/generic.py)
- **Upstream DEF CON 29 badge firmware:** [`compukidmike/Defcon29`](https://github.com/compukidmike/Defcon29) — MK Factor, DC29 badge team.

---

*Published by **Mata Faca** — security research, education, and evangelism.
Engineer byline: **Dallan Wagner**. Source repository:
[`dallanwagz/Defcon29-mute-button`](https://github.com/dallanwagz/Defcon29-mute-button).*
