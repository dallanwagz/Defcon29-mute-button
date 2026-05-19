# AGENTS.md — working conventions for this fork

Short working‑conventions doc for contributors, human or AI. The
load‑bearing setup‑and‑gotchas reference is [`CLAUDE.md`](CLAUDE.md);
this file just summarises the rules a contributor needs in their head
before reading code.

## Repository layout

- `Firmware/Source/DC29/` — ASF/SAMD21 firmware. Build with the bundled
  Makefile on macOS, or open `Firmware/Source/Defcon29.atsln` in
  Microchip Studio on Windows. **Both
  `<armgcc.linker.miscellaneous.LinkerFlags>` entries in the cproj must
  point at `src/samd21g16b_flash.ld`.**
- `dc29/` — Python package: `bridges/`, `tui/`, `cli.py`,
  `protocol.py`, `config.py`. Bridges are context‑aware app hooks.
- `web/dc29-config/` — WebSerial browser config UI (vanilla JS).
  Deployed via GitHub Pages.
- `docs/` — long‑form material. `docs/spine/` is the canonical source
  series; `docs/hacker/` is deeper reference content.
- `tools/` — helper scripts (`flash-samba`, launchd installer, etc.).

## Firmware build invariants

These are easy to break and hard to debug. Before touching `*.cproj`,
`*.ld`, or the Makefile:

- Chip define is **only** `__SAMD21G16B__`. Never `__SAMD21J18A__`.
- Linker script is `src/samd21g16b_flash.ld`. **Both** linker‑flag
  entries in the cproj must reference it.
- Release configuration only. Debug builds have miscompiles around the
  splash flow.
- `-fcommon -flto` are load‑bearing on GCC 15. Without `-fcommon`,
  shared globals across ASF translation units stop linking; without
  `-flto` the firmware exceeds 56 KB.
- After a successful build the Makefile prints `41xxx / 57344` bytes.
  Anything that drops that line is a regression.

## EEPROM discipline

`FIRMWARE_VERSION` in `main.h` is the EEPROM layout key. **Only bump
it when the EEPROM layout actually changes** — bumping it wipes the
user's challenge/game data and macro keymaps. There is no migration
path for users with stock badge progress.

## Bridge authorship

Always add new app bridges through the `/dc29-add-app` skill (or the
checklist it enforces if you prefer to write by hand). The positional
colour rule — B1 green / B2 cool blue / B3 amber / B4 warm red — is
non‑negotiable across every app. Slightly imperfect semantic fits are
fine; breaking the position rule is not.

The bridge priority chain (`dc29/bridges/registry.py`) is:

1. Teams (Local API) — highest.
2. Focused web app → focused native app — context‑aware.
3. EEPROM keymap fallback — what the firmware does on its own.

`BridgeManager.reconcile()` diffs running vs enabled. The TTL cache in
`_get_active_app()` is there because 15+ concurrent `osascript` calls
flood macOS System Events. Do not revert it.

## WebSerial UI rule

Any change under `web/dc29-config/**` must trigger
`tests/web/smoke_web.py` (Playwright) against the deployed GitHub Pages
URL, and the result must be `PASS: 43    FAIL: 0` (or higher pass
count if you've added assertions). Visual review at source level has
been bitten enough times that this is now mandatory before a change
ships. See [`CLAUDE.md`](CLAUDE.md) for the recipe.

## Safety

If you are adding anything that drives a strobe, large transient
brightness changes, or rapid colour swaps on the LEDs, read
[`SAFETY.md`](SAFETY.md) first.

## Disclosure

If you find a real vulnerability in Microsoft Teams, Slack, Outlook, a
Local‑API surface, BlackHole, or any embedded badge dependency: do not
post details in a public issue. Reach out privately first and let the
upstream maintainer decide on a disclosure timeline.

## Commit etiquette

- Logical units, clear messages, no `--no-verify`, no
  `--no-gpg-sign` unless you understand why you need it.
- AI‑assisted commits include
  `Co-Authored-By: Paperclip <noreply@paperclip.ing>` (or whatever
  trailer your tooling expects) so the audit trail stays clean.
- Don't push secrets: Teams tokens at `~/.dc29_teams_token`, Spotify
  tokens at `~/.dc29_spotify_token`, OAuth client IDs, real badge
  challenge data. Scrub before commit.

That's the short version. For the full setup, build flags, flash
recipe, Teams pairing flow, Playwright runner, and gotcha catalogue,
read [`CLAUDE.md`](CLAUDE.md).
