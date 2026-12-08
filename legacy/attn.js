#!/usr/bin/env node
// attn.js - talk to the running daemon.
//   node attn.js status            current state as JSON
//   node attn.js clear             clear every alert
//   node attn.js test [secs] [badge]   light test pattern (one waiting, one done, Slack badge) then clear
//   node attn.js snooze [minutes]  stop the meeting pulse (until the current meeting ends, or for N minutes)
//   node attn.js refresh           re-fetch the calendar feed now
//   node attn.js events [minutes]  list meetings from the configured feed for the next N minutes (default 480)
//   node attn.js probe             watch Claude's on-screen windows live (open the quick entry to calibrate)
//   node attn.js send '<json>'     raw message, e.g. '{"source":"claude","event":"Stop","session":"x"}'
'use strict';
const net = require('net'), fs = require('fs'), path = require('path');
const cfg = JSON.parse(fs.readFileSync(path.join(__dirname, 'config.json'), 'utf8'));
const [cmd, a, b] = process.argv.slice(2);
if (cmd === 'events') { if (!cfg.meeting || !cfg.meeting.icsUrl) { console.error('config.json meeting.icsUrl is not set'); process.exit(1); } require('child_process').spawn(process.execPath, [path.join(__dirname, 'ics.js'), cfg.meeting.icsUrl, a || '480'], { stdio: 'inherit' }); return; }
if (cmd === 'probe') { require('child_process').spawn(path.join(__dirname, 'wootattn-helper'), ['watch', (cfg.invoke && cfg.invoke.app) || 'Claude'], { stdio: 'inherit' }); return; }
const msg = cmd === 'status' ? { cmd } : cmd === 'clear' ? { cmd } : cmd === 'test' ? { cmd, seconds: +(a || 5), badge: b ?? 3 } : cmd === 'snooze' ? { cmd, minutes: a ? +a : 0 } : cmd === 'refresh' ? { cmd } : cmd === 'send' ? JSON.parse(a) : null;
if (!msg) { console.log(fs.readFileSync(__filename, 'utf8').split('\n').slice(1, 10).join('\n')); process.exit(1); }
const s = net.connect(cfg.socket);
s.setEncoding('utf8');
s.on('connect', () => s.write(JSON.stringify(msg) + '\n'));
s.on('data', d => { process.stdout.write(d); s.end(); });
s.on('error', e => { console.error(`daemon not reachable at ${cfg.socket}: ${e.message}`); process.exit(1); });
s.on('close', () => process.exit(0));
setTimeout(() => process.exit(0), cmd === 'refresh' ? 30000 : 1500);
