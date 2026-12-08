#!/bin/sh
# Removes the launch agent and our hook entries from ~/.claude/settings.json. Leaves this folder alone.
set -e
SETTINGS="$HOME/.claude/settings.json"; LABEL=com.wootattn.daemon
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$PLIST"
if [ -f "$SETTINGS" ]; then
  node - "$SETTINGS" <<'JS'
const fs = require('fs'); const file = process.argv[2];
const s = JSON.parse(fs.readFileSync(file, 'utf8'));
for (const ev of Object.keys(s.hooks || {})) {
  s.hooks[ev] = s.hooks[ev].map(g => ({ ...g, hooks: g.hooks.filter(h => !(h.command || '').includes('wootattn-hook.sh')) })).filter(g => g.hooks.length);
  if (!s.hooks[ev].length) delete s.hooks[ev];
}
if (s.hooks && !Object.keys(s.hooks).length) delete s.hooks;
fs.writeFileSync(file, JSON.stringify(s, null, 2) + '\n');
console.log('hooks removed from ' + file);
JS
fi
echo "uninstalled"
for b in /opt/homebrew/bin /usr/local/bin "$HOME/bin"; do [ -f "$b/wootattn" ] && rm -f "$b/wootattn" && echo "removed $b/wootattn"; done
