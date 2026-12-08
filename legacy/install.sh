#!/bin/sh
# install.sh [--no-launchd] [--no-hooks]
# Installs the Claude Code hooks (user settings) and a launchd agent for the daemon, with absolute
# paths into THIS folder. Re-run after moving the folder; entries are replaced, not duplicated.
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
NODE=$(command -v node) || { echo "node not found on PATH"; exit 1; }
SETTINGS="$HOME/.claude/settings.json"
PLIST="$HOME/Library/LaunchAgents/com.wootattn.daemon.plist"
LABEL=com.wootattn.daemon
HOOK="$DIR/wootattn-hook.sh"
DO_HOOKS=1; DO_LAUNCHD=1
for a in "$@"; do case "$a" in --no-launchd) DO_LAUNCHD=0;; --no-hooks) DO_HOOKS=0;; esac; done

# A `wootattn` command on the PATH, so the CLI works from any folder (homebrew's bin, else ~/bin).
BIN=/opt/homebrew/bin; [ -w "$BIN" ] || BIN=/usr/local/bin; [ -w "$BIN" ] || { BIN="$HOME/bin"; mkdir -p "$BIN"; }
printf '#!/bin/sh\nexec node "%s/attn.js" "$@"\n' "$DIR" > "$BIN/wootattn" && chmod +x "$BIN/wootattn" && echo "command installed: $BIN/wootattn"
case ":$PATH:" in *":$BIN:"*) ;; *) echo "note: $BIN is not on your PATH; add it or call $BIN/wootattn";; esac

# Build the macOS probe helper (Claude panel + mic detection) when swiftc is available.
if [ ! -x "$DIR/wootattn-helper" ] || [ "$DIR/helper.swift" -nt "$DIR/wootattn-helper" ]; then
  if command -v swiftc >/dev/null 2>&1; then
    echo "building wootattn-helper..."; swiftc -O -o "$DIR/wootattn-helper" "$DIR/helper.swift" || echo "helper build failed; Claude panel detection will be off"
  else echo "swiftc not found (install Xcode command line tools); Claude panel detection will be off"; fi
fi

if [ "$DO_HOOKS" = 1 ]; then
  mkdir -p "$HOME/.claude"
  [ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
  cp "$SETTINGS" "$SETTINGS.bak-wootattn"
  "$NODE" - "$SETTINGS" "$HOOK" <<'JS'
const fs = require('fs');
const [file, hook] = process.argv.slice(2);
const s = JSON.parse(fs.readFileSync(file, 'utf8'));
s.hooks = s.hooks || {};
const mine = c => typeof c === 'string' && c.includes('wootattn-hook.sh');
// drop any previous entries of ours (any path), keep everything else untouched
for (const ev of Object.keys(s.hooks)) {
  s.hooks[ev] = (s.hooks[ev] || []).map(g => ({ ...g, hooks: (g.hooks || []).filter(h => !mine(h.command)) })).filter(g => g.hooks.length);
  if (!s.hooks[ev].length) delete s.hooks[ev];
}
const cmd = ev => `sh "${hook}" ${ev} 2>/dev/null || true`;
const entry = (ev, matcher) => ({ ...(matcher ? { matcher } : {}), hooks: [{ type: 'command', command: cmd(ev), async: true, timeout: 5 }] });
const add = (ev, matcher) => { (s.hooks[ev] = s.hooks[ev] || []).push(entry(ev, matcher)); };
add('Notification', 'permission_prompt|idle_prompt|elicitation_dialog');
add('Stop'); add('UserPromptSubmit'); add('SessionStart'); add('SessionEnd');
add('PostToolUse');
fs.writeFileSync(file, JSON.stringify(s, null, 2) + '\n');
console.log(`hooks written to ${file} (backup at ${file}.bak-wootattn)`);
JS
fi

if [ "$DO_LAUNCHD" = 1 ]; then
  mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
  cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$NODE</string><string>$DIR/attnd.js</string></array>
  <key>WorkingDirectory</key><string>$DIR</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/wootattn.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/wootattn.log</string>
</dict></plist>
PL
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  pkill -f "node .*attnd.js" 2>/dev/null || true   # a foreground/test instance would fight over the socket and the bar
  sleep 0.5
  launchctl bootstrap "gui/$(id -u)" "$PLIST"
  echo "launch agent $LABEL loaded (log: ~/Library/Logs/wootattn.log)"
fi
echo "done. socket: /tmp/wootattn.sock  status: node \"$DIR/attn.js\" status"
