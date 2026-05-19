#!/usr/bin/env bash
#
# dc29-autostart-launch.sh — open a visible terminal window and start the
# DC29 badge TUI inside it.
#
# Invoked at login by the launchd agent installed via `dc29 autostart install`.
#
# Usage:
#   dc29-autostart-launch.sh <dc29-binary> [dc29-start-args...]
#
# Strategy (macOS):
#   1. open runner.command  — asks LaunchServices to open using the system
#                             default terminal (Terminal.app unless the user
#                             has changed it with `duti` or iTerm's "Make
#                             Default Terminal" preference).
#   2. Fallback: open -a "Terminal" runner.command  — explicit Terminal.app,
#                             always present on macOS.
#   3. Headless: exec dc29 flow <args>  — no TUI; bridge manager still runs.
#
# Using LaunchServices (open) rather than AppleScript means no
# Privacy & Security → Automation permission is required.
#
# Quitting the TUI (press q) closes the shell because the runner uses exec.
# Launchd treats this script as a one-shot dispatcher (KeepAlive=false in the
# installed plist).  Restart with:
#   launchctl kickstart -k "gui/$UID/com.dc29-badge.start"
# or simply: dc29 start

set -uo pipefail

if [[ $# -lt 1 ]]; then
    echo "usage: $0 <dc29-binary> [dc29-start-args...]" >&2
    exit 64
fi

DC29_BIN="$1"; shift

# Build a self-deleting runner with a .command extension so macOS opens it
# as an executable shell script in Terminal.app (or the user's default
# terminal app if they have changed the .command file handler).
#
# mktemp on macOS requires XXXXXX at the END; we create the temp file then
# rename it to add the .command suffix.
_base="$(mktemp -t dc29-autostart)"
RUNNER="${_base}.command"
mv "$_base" "$RUNNER"
chmod 700 "$RUNNER"

{
    printf '#!/bin/bash\n'
    # Self-delete before exec: shell has buffered the rest of the script, so
    # removing the file is safe and leaves no temp debris.
    printf 'rm -f -- %q\n' "$RUNNER"
    printf 'exec '
    printf '%q ' "$DC29_BIN" start "$@"
    printf '\n'
} > "$RUNNER"

# Try the user's default terminal handler first (respects iTerm or other
# terminal apps set as default via duti / iTerm preferences).
if open "$RUNNER" 2>/dev/null; then
    exit 0
fi

# Explicit Terminal.app fallback — always present on macOS.
if [[ -d "/System/Applications/Utilities/Terminal.app" \
   || -d "/Applications/Utilities/Terminal.app" ]]; then
    if open -a "Terminal" "$RUNNER" 2>/dev/null; then
        exit 0
    fi
    echo "dc29-autostart-launch: Terminal.app open failed, running headless" >&2
fi

# No terminal reachable — run bridges headless (no TUI).
echo "dc29-autostart-launch: no terminal reachable, running headless flow" >&2
rm -f -- "$RUNNER"
exec "$DC29_BIN" flow "$@"
