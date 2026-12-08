#!/bin/sh
# hook.sh EVENT - Claude Code hook relay. Reads the hook JSON on stdin, forwards
# {source, event, session, type} to the attention daemon's socket. Never blocks Claude:
# nc times out after 1s and every failure is swallowed.
SOCK="${WOOTATTN_SOCK:-/tmp/wootattn.sock}"
in=$(cat)
sid=$(printf '%s' "$in" | sed -n 's/.*"session_id": *"\([^"]*\)".*/\1/p' | head -1)
typ=$(printf '%s' "$in" | sed -n 's/.*"notification_type": *"\([^"]*\)".*/\1/p' | head -1)
cwd=$(printf '%s' "$in" | sed -n 's/.*"cwd": *"\([^"]*\)".*/\1/p' | head -1)
[ -S "$SOCK" ] || exit 0
printf '{"source":"claude","event":"%s","session":"%s","type":"%s","cwd":"%s"}\n' "$1" "$sid" "$typ" "$cwd" \
  | /usr/bin/nc -U -w 1 "$SOCK" >/dev/null 2>&1 || true
exit 0
