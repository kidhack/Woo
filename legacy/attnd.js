#!/usr/bin/env node
// attnd.js - attention daemon for the Wooting 80HE+ light bar.
// Lights the top LEDs when a Claude Code session is waiting on you or has finished a turn
// (solid orange while the Claude quick-entry panel is open), the bottom LEDs when Slack's Dock
// badge shows unread messages, and pulses white when a calendar meeting is on and you are not in
// a Zoom call. Everything is RAM-only on the keyboard; the global bar animation keeps running
// underneath.
//
//   node attnd.js [--config path]     run in the foreground (launchd runs it this way too)
//
// Claude state comes from the desktop app's own per-session files (claude.source "app": the same
// facts behind the sidebar dots: needs input = orange, finished and unread = cyan), or from the
// Claude Code hooks alone (claude.source "hooks"). In app mode the hooks only trigger a rescan.
//
// Inputs: newline-delimited JSON on the unix socket (see wootattn-hook.sh and attn.js), plus polls:
// Slack's badge via `lsappinfo`, Claude's on-screen windows via ./wootattn-helper, the Zoom
// in-meeting process via `pgrep`, and an iCalendar feed (config meeting.icsUrl) via ./ics.js.
'use strict';
const fs = require('fs'), net = require('net'), path = require('path'), { execFile } = require('child_process');
const W = require('./wootbar');
const ics = require('./ics');

const argv = process.argv.slice(2);
const cfgPath = argv[argv.indexOf('--config') + 1] && argv.includes('--config') ? argv[argv.indexOf('--config') + 1] : path.join(__dirname, 'config.json');
const cfg = JSON.parse(fs.readFileSync(cfgPath, 'utf8'));
const log = (...a) => console.log(new Date().toISOString(), ...a);
const color = s => { const c = parseInt(s, 16); return [c >> 16 & 255, c >> 8 & 255, c & 255]; };

// ---------- state ----------
const claude = new Map();          // session id -> { state: 'waiting' | 'done', since, cwd, title }
const appMode = (cfg.claude.source || 'app') === 'app';
const sessionsDir = (cfg.claude.sessionsDir || '~/Library/Application Support/Claude/claude-code-sessions').replace(/^~/, process.env.HOME);
const fileCache = new Map();       // path -> { mtime, state, since, title, cwd, activity }
let slack = { badge: null };       // badge label string from lsappinfo, or null
let invoking = false;              // a Claude floating panel (quick entry / voice) is on screen
const meeting = { events: [], fetchedAt: 0, error: null, inCall: false, current: null, snoozedUntil: 0 };
let slot = null, lastSig = null, animTimer = null;
const helper = path.join(__dirname, 'wootattn-helper');
let helperOk = fs.existsSync(helper);
const phase = ms => ms > 0 && Math.floor(Date.now() / ms) % 2 === 1;   // square wave for blink / pulse

// ---------- keyboard ----------
// node-hid opens the interface exclusively on macOS, which would lock Wootility and the Background
// Service out. So the device is opened per transaction and closed at once; writes are rare.
function withBar(fn) {
  let b = null;
  try { b = new W.Bar(m => log('hid:', m)); }
  catch (e) { if (keyboardSeen) { log('keyboard not available:', e.message); keyboardSeen = false; lastSig = null; } return; }
  if (!keyboardSeen) { log(`keyboard: ${b.info.product}`); keyboardSeen = true; lastSig = null; }
  try { return fn(b); }
  catch (e) { log('hid error:', e.message); lastSig = null; }
  finally { try { b.close(); } catch {} }
}
let keyboardSeen = false;

// ---------- render ----------
// The 80HE+ rejects a bar profile with more than MAX_LAYERS layers (the whole upload is dropped and
// the bar keeps its previous state), so the bar is composed per LED and then compressed into runs
// of identical color, one solid layer per run.
const MAX_LAYERS = 4;
function paint(px, range, items) {
  // range [from, to] inclusive, fills from `from` toward `to`
  const [from, to] = range, step = from <= to ? 1 : -1, size = Math.abs(to - from) + 1;
  items.slice(0, size).forEach((c, i) => { px[from + i * step] = c; });
}
function runsToLayers(px) {
  const layers = []; let i = 0;
  while (i < px.length) {
    if (px[i] === null) { i++; continue; }
    let j = i; while (j + 1 < px.length && px[j + 1] !== null && px[j + 1].join() === px[i].join()) j++;
    layers.push(W.solidLayer(px[i], i, j)); i = j + 1;
  }
  if (layers.length > MAX_LAYERS) { if (!warnedLayers) { log(`more than ${MAX_LAYERS} bar layers; dropping the lowest ones`); warnedLayers = true; } layers.length = MAX_LAYERS; }
  return layers;
}
let warnedLayers = false;
// Claude fills from the top, Slack from the bottom, each taking as many LEDs as it has items.
// When they would need more than the bar has, both are scaled down proportionally (largest
// remainder, at least one LED each) so the split still shows the balance between them.
function split(nc, ns, total) {
  if (nc + ns <= total) return [nc, ns];
  let c = Math.round(total * nc / (nc + ns));
  if (nc > 0) c = Math.max(1, c); if (ns > 0) c = Math.min(total - 1, c);
  return [c, total - c];
}
function layersFor() {
  const C = cfg.claude, S = cfg.slack, I = cfg.invoke || {}, M = cfg.meeting || {}, N = W.BAR_LEDS;
  const px = Array(N).fill(null);
  if (cfg.globalEffect === false && cfg.background && cfg.background !== '000000') px.fill(color(cfg.background));
  const sessions = [...claude.values()].sort((a, b) => (a.state === b.state ? a.since - b.since : a.state === 'waiting' ? -1 : 1));
  const n = slackCount(), ns = n === 'dot' ? 1 : n;
  const [nc, nsl] = split(sessions.length, ns, N);
  const blinkOn = phase(C.blinkMs);
  paint(px, [0, N - 1], sessions.slice(0, nc).map(s => s.state === 'waiting' ? color(blinkOn ? C.waitingBlinkColor : C.waitingColor) : color(C.doneColor)));
  paint(px, [N - 1, 0], n === 'dot' ? [color(S.dotColor)] : Array.from({ length: nsl }, () => color(S.color)));
  if (invoking && I.enabled !== false) paint(px, [0, N - 1], Array(Math.max(nc, I.leds || 3)).fill(color(I.color || 'ff8c00')));
  if (meetingDue()) paint(px, [0, N - 1], Array(N).fill(color(phase(M.pulseMs) ? M.lowColor || '303030' : M.color || 'ffffff')));
  return runsToLayers(px);
}
// the meeting to pulse for, or null: a (Zoom) event that has started (minus leadMinutes), not ended, not given up
// on, not snoozed, while no Zoom meeting process is running
function meetingDue() {
  const M = cfg.meeting || {}; if (!M.icsUrl || meeting.inCall) return null;
  const now = Date.now(); if (now < meeting.snoozedUntil) return null;
  return meeting.events.find(e => e.start - (M.leadMinutes ?? 1) * 60000 <= now && now < Math.min(e.end, e.start + (M.giveUpMinutes ?? 10) * 60000)) || null;
}
function slackCount() {
  const b = slack.badge; if (b === null || b === '') return 0;
  const n = parseInt(b, 10); if (!isNaN(n)) return n; return 'dot';
}
function render(force = false) {
  const layers = layersFor();
  const sig = JSON.stringify([slot, layers]);
  if (!force && sig === lastSig) return;
  withBar(b => {
    if (slot === null) { slot = b.activeSlot(); if (slot === null) throw new Error('no reply to profile query'); }
    // always send an explicit brightness: the firmware keeps the last one it was given otherwise
    const brightness = cfg.brightness === undefined ? 255 : Math.max(0, Math.min(255, Math.round(cfg.brightness)));
    // globalEffect false: the daemon owns the bar (unlit LEDs are off, or cfg.background); otherwise alerts sit over the global animation
    b.upload(slot, { layers, inheritGlobal: cfg.globalEffect !== false, brightness });
    lastSig = sig;
  });
  // animate only while something blinks (waiting session) or pulses (missed meeting); ticks re-render only on a phase flip
  const animating = ([...claude.values()].some(s => s.state === 'waiting') && cfg.claude.blinkMs > 0) || (meetingDue() && (cfg.meeting.pulseMs || 0) > 0);
  if (animating && !animTimer) animTimer = setInterval(() => render(), 100);
  if (!animating && animTimer) { clearInterval(animTimer); animTimer = null; }
}

// ---------- events ----------
// ---------- Claude state from the desktop app's session files ----------
// Each file is the app's record of one session. Derived like the sidebar: a turn open after the last
// turn edge = working; the last turn's wrap-up asked the user something and no user message came
// after it = needs input; the last turn ended after the session was last focused = unread.
function deriveState(d) {
  if (d.isArchived) return null;
  const edge = d.lastTurnEdgeAt || 0, focus = d.lastFocusedAt || 0, user = d.latestUserFrameAt || 0;
  if (d.turnOpenAt && d.turnOpenAt > edge) return null;                       // working
  // standingAsk is the app's own "needs input" marker: set when a turn ends with a question for the
  // user, removed once the user answers
  if (d.standingAsk && d.standingAsk.at) return 'waiting';
  if (edge > focus) return 'done';
  return null;
}
let scanWarned = false, scanTimer = null;
function scanSessions() {
  if (!appMode) return;
  let files = [];
  try { for (const org of fs.readdirSync(sessionsDir)) { const p1 = path.join(sessionsDir, org); if (!fs.statSync(p1).isDirectory()) continue; for (const u of fs.readdirSync(p1)) { const p2 = path.join(p1, u); if (!fs.statSync(p2).isDirectory()) continue; for (const f of fs.readdirSync(p2)) if (f.startsWith('local_') && f.endsWith('.json')) files.push(path.join(p2, f)); } } }
  catch (e) { if (!scanWarned) { log(`cannot read ${sessionsDir}: ${e.message}; falling back to hook events only`); scanWarned = true; } return; }
  const seen = new Set(), cutoff = Date.now() - cfg.claude.staleMinutes * 60000;
  for (const f of files) {
    seen.add(f);
    let st; try { st = fs.statSync(f); } catch { continue; }
    const c = fileCache.get(f);
    if (c && c.mtime === st.mtimeMs) continue;
    let d; try { d = JSON.parse(fs.readFileSync(f, 'utf8')); } catch { continue; }   // mid-write; next scan gets it
    fileCache.set(f, { mtime: st.mtimeMs, state: deriveState(d), since: d.lastTurnEdgeAt || 0, title: d.title || '', cwd: d.cwd, activity: d.lastActivityAt || 0, focused: d.lastFocusedAt || 0, id: d.sessionId || f });
  }
  for (const f of [...fileCache.keys()]) if (!seen.has(f)) fileCache.delete(f);
  // the session open in the app (latest focus) shows no dot in the sidebar, so it gets no LED either
  let open = null; for (const c of fileCache.values()) if (!open || c.focused > open.focused) open = c;
  const next = new Map();
  for (const c of fileCache.values()) if (c !== open && c.state && c.activity >= cutoff && (c.state === 'waiting' || cfg.claude.doneAlert)) next.set(c.id, { state: c.state, since: c.since, cwd: c.cwd, title: c.title });
  const before = JSON.stringify([...claude].sort()), after = JSON.stringify([...next].sort());
  if (before !== after) {
    claude.clear(); for (const [k, v] of next) claude.set(k, v);
    const w = [...next.values()].filter(s => s.state === 'waiting').length;
    log(`claude sessions: ${w} waiting, ${next.size - w} unread${next.size ? ' | ' + [...next.values()].map(s => `${s.state === 'waiting' ? '!' : '*'}${s.title.slice(0, 30)}`).join(', ') : ''}`);
    render();
  }
}
function onClaude(m) {
  const id = m.session || 'unknown', ev = m.event || '';
  const C = cfg.claude;
  if (appMode) { clearTimeout(scanTimer); scanTimer = setTimeout(scanSessions, 400); return; }   // the app writes its file right after
  if (ev === 'Notification') {
    if (!C.waitingTypes.includes(m.type || '')) return log(`claude ${id.slice(0, 8)}: ignoring notification type "${m.type}"`);
    claude.set(id, { state: 'waiting', since: Date.now(), cwd: m.cwd });
  } else if (ev === 'Stop') {
    if (C.doneAlert) claude.set(id, { state: 'done', since: Date.now(), cwd: m.cwd }); else claude.delete(id);
  } else if (['UserPromptSubmit', 'PostToolUse', 'PreToolUse', 'SessionStart', 'SessionEnd'].includes(ev)) {
    claude.delete(id);
  } else return log(`claude ${id.slice(0, 8)}: unknown event ${ev}`);
  log(`claude ${id.slice(0, 8)}: ${ev}${m.type ? ' ' + m.type : ''} -> ${claude.has(id) ? claude.get(id).state : 'clear'} (${claude.size} active)`);
  render();
}
function status() {
  const cur = meetingDue(), next = meeting.events.find(e => e.start > Date.now());
  const n = slackCount(), [nc, ns] = split(claude.size, n === 'dot' ? 1 : n, W.BAR_LEDS);
  const ev = e => e && { title: e.title, start: new Date(e.start).toISOString(), end: new Date(e.end).toISOString() };
  return { keyboard: keyboardSeen ? { slot } : null, slack, claude: Object.fromEntries([...claude].map(([k, v]) => [k, v])), invoking, leds: { claude: nc, slack: ns },
    meeting: { configured: !!(cfg.meeting && cfg.meeting.icsUrl), inCall: meeting.inCall, due: ev(cur), next: ev(next), events: meeting.events.length,
      fetchedAt: meeting.fetchedAt ? new Date(meeting.fetchedAt).toISOString() : null, error: meeting.error, snoozedUntil: meeting.snoozedUntil ? new Date(meeting.snoozedUntil).toISOString() : null },
    layers: layersFor().length };
}
function handle(m, sock) {
  if (m.cmd === 'status') return sock.write(JSON.stringify(status()) + '\n');
  if (m.cmd === 'clear') { claude.clear(); fileCache.clear(); slack.badge = null; meeting.snoozedUntil = Date.now() + 60000; log('cleared by request'); render(); return sock.write('cleared; the bar refills from the app and Slack on the next poll\n'); }
  if (m.cmd === 'snooze') { const cur = meetingDue(); meeting.snoozedUntil = m.minutes ? Date.now() + m.minutes * 60000 : cur ? cur.end : Date.now() + 30 * 60000; log(`meeting alerts snoozed until ${new Date(meeting.snoozedUntil).toISOString()}`); render(); return sock.write(`meeting alerts snoozed until ${new Date(meeting.snoozedUntil).toLocaleTimeString()}\n`); }
  if (m.cmd === 'refresh') {
    if (!cfg.meeting || !cfg.meeting.icsUrl) return sock.write('no calendar feed configured (meeting.icsUrl)\n');
    return fetchMeetings(true).then(() => { const nx = meeting.events.find(e => e.end > Date.now()); sock.write(meeting.error ? `calendar fetch failed: ${meeting.error}\n` : `calendar refreshed: ${meeting.events.length} meeting(s) in the next week${nx ? `, next "${nx.title}" at ${new Date(nx.start).toLocaleString()}` : ''}\n`); });
  }
  if (m.cmd === 'test') { if (appMode) fileCache.clear(); claude.set('test-waiting', { state: 'waiting', since: Date.now() }); claude.set('test-done', { state: 'done', since: Date.now() }); slack.badge = String(m.badge ?? 3); render(); setTimeout(() => { claude.delete('test-waiting'); claude.delete('test-done'); slack.badge = null; render(); }, (m.seconds || 5) * 1000); return; }
  if (m.source === 'claude') return onClaude(m);
  if (m.source === 'slack') { slack.badge = m.badge ?? null; return render(); }
  log('unknown message', JSON.stringify(m));
}

// ---------- polls ----------
function pollSlack() {
  execFile('/usr/bin/lsappinfo', ['info', '-only', 'StatusLabel', cfg.slack.app], { timeout: 1500 }, (err, out) => {
    const m = !err && /"label"="([^"]*)"/.exec(out || '');
    const badge = m ? m[1] : null;
    if (badge !== slack.badge) { log(`slack badge: ${JSON.stringify(badge)}`); slack.badge = badge; render(); }
  });
}
function pollKeyboard() {
  withBar(b => {
    const s = b.activeSlot();
    if (s === null) throw new Error('no reply to profile query');
    if (s !== slot) { log(`profile slot ${slot} -> ${s}`); slot = s; lastSig = null; }
  });
  if (lastSig === null) render();
}
function pollInvoke() {
  if (!helperOk || !cfg.invoke || cfg.invoke.enabled === false) return;
  execFile(helper, ['probe', cfg.invoke.app || 'Claude'], { timeout: 1500 }, (err, out) => {
    if (err) { log('helper failed, Claude panel detection off:', err.message); helperOk = false; return; }
    let p; try { p = JSON.parse(out); } catch { return; }
    const [lo, hi] = cfg.invoke.layers || [1, 1000];
    const panels = p.windows.filter(w => w.layer >= lo && w.layer <= hi);
    const now = panels.length > 0;
    if (now !== invoking) { invoking = now; log(`claude panel ${now ? 'open' : 'closed'}${now ? ' ' + panels.map(w => `layer ${w.layer} ${w.w}x${w.h}`).join(', ') : ''} (mic ${p.mic ? 'live' : 'idle'})`); render(); }
  });
}
function pollZoom() {
  const M = cfg.meeting || {}; if (!M.icsUrl) return;
  execFile('/usr/bin/pgrep', ['-x', M.inCallProcess || 'CptHost'], { timeout: 1500 }, err => {
    const inCall = !err;
    if (inCall !== meeting.inCall) { meeting.inCall = inCall; log(`zoom call ${inCall ? 'started' : 'ended'}`); render(); }
  });
}
function fetchMeetings(force = false) {
  const M = cfg.meeting || {}; if (!M.icsUrl) return Promise.resolve();
  if (!force && Date.now() - meeting.fetchedAt < (M.refreshMinutes || 5) * 60000) return Promise.resolve();
  meeting.fetchedAt = Date.now();
  return ics.fetchText(M.icsUrl).then(text => {
    if (!/BEGIN:VCALENDAR/.test(text)) throw new Error('not an iCalendar feed (got ' + (/^\s*</.test(text) ? 'an HTML page' : 'something else') + '); use the "Secret address in iCal format" from Google Calendar settings, which ends in basic.ics');
    const now = Date.now();
    const all = ics.instances(text, now - 12 * 3600000, now + 7 * 86400000);
    const me = (M.myEmail || '').toLowerCase();
    const keep = all.filter(e => {
      if (e.status === 'CANCELLED') return false;
      if (M.skipFree !== false && e.transp === 'TRANSPARENT') return false;
      if (M.zoomOnly !== false && !/zoom\.us/i.test(e.location + ' ' + e.description + ' ' + e.url)) return false;
      if (me && e.attendees.some(a => a.email === me && a.partstat === 'DECLINED')) return false;
      return true;
    });
    const changed = JSON.stringify(keep.map(e => [e.uid, e.start, e.end])) !== JSON.stringify(meeting.events.map(e => [e.uid, e.start, e.end]));
    meeting.events = keep; meeting.error = null;
    if (changed) { const nx = keep.find(e => e.end > now); log(`calendar: ${keep.length} meeting(s) in window${nx ? `, next "${nx.title}" at ${new Date(nx.start).toLocaleString()}` : ''}`); render(); }
  }).catch(e => { if (meeting.error !== e.message) log('calendar fetch failed:', e.message); meeting.error = e.message; });
}
function expire() {
  if (appMode) return;
  const cutoff = Date.now() - cfg.claude.staleMinutes * 60000; let n = 0;
  for (const [k, v] of claude) if (v.since < cutoff) { claude.delete(k); n++; }
  if (n) { log(`expired ${n} stale claude alert(s)`); render(); }
}

// ---------- socket ----------
try { fs.unlinkSync(cfg.socket); } catch {}
const server = net.createServer(sock => {
  let buf = '';
  sock.setEncoding('utf8');
  sock.on('data', d => {
    buf += d; let i;
    while ((i = buf.indexOf('\n')) >= 0) {
      const line = buf.slice(0, i).trim(); buf = buf.slice(i + 1);
      if (!line) continue;
      let m; try { m = JSON.parse(line); } catch { log('bad json:', line.slice(0, 120)); continue; }
      let r; try { r = handle(m, sock); } catch (e) { log('handler error:', e.message); }
      if (m.cmd !== 'status') { if (r && typeof r.then === 'function') r.then(() => sock.end(), () => sock.end()); else sock.end(); }
    }
  });
  sock.on('error', () => {});
});
server.listen(cfg.socket, () => { fs.chmodSync(cfg.socket, 0o600); log(`listening on ${cfg.socket}`); });

// ---------- lifecycle ----------
function shutdown(sig) {
  log(`${sig}: clearing bar and exiting`);
  withBar(b => b.reset(slot === null ? b.activeSlot() : slot));
  try { fs.unlinkSync(cfg.socket); } catch {}
  process.exit(0);
}
process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));

pollKeyboard(); scanSessions(); render(true); pollSlack(); pollInvoke(); pollZoom(); fetchMeetings();
setInterval(() => { pollKeyboard(); scanSessions(); pollSlack(); pollZoom(); fetchMeetings(); expire(); render(); }, cfg.pollMs);
log(`claude state source: ${appMode ? 'desktop app session files' : 'hook events'}`);
setInterval(pollInvoke, (cfg.invoke && cfg.invoke.pollMs) || 500);
if (!helperOk) log('wootattn-helper not built; Claude panel detection off (run install.sh or: swiftc -O -o wootattn-helper helper.swift)');
