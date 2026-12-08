// ics.js - minimal iCalendar reader for the attention daemon: fetches a feed (Google Calendar's
// "secret address in iCal format" works) and returns the event instances that overlap a time window.
// Handles TZID/UTC/floating times, RRULE (DAILY, WEEKLY, MONTHLY, YEARLY with INTERVAL, COUNT, UNTIL,
// BYDAY, BYMONTHDAY), EXDATE and RECURRENCE-ID overrides. All-day events are ignored.
'use strict';
const https = require('https'), http = require('http');

function fetchText(url, timeoutMs = 15000) {
  if (!/^https?:/.test(url)) return new Promise((res, rej) => require('fs').readFile(url.replace(/^file:\/\//, ''), 'utf8', (e, t) => e ? rej(e) : res(t)));  // local .ics file, handy for testing
  return new Promise((resolve, reject) => {
    const mod = url.startsWith('http:') ? http : https;
    const req = mod.get(url, { headers: { 'user-agent': 'wootattn/1' } }, res => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) { res.resume(); return fetchText(new URL(res.headers.location, url).href, timeoutMs).then(resolve, reject); }
      if (res.statusCode !== 200) { res.resume(); return reject(new Error(`HTTP ${res.statusCode}`)); }
      let s = ''; res.setEncoding('utf8'); res.on('data', d => s += d); res.on('end', () => resolve(s));
    });
    req.on('error', reject); req.setTimeout(timeoutMs, () => req.destroy(new Error('timeout')));
  });
}

// ---- time helpers: "wall" numbers are Date.UTC() of the local wall-clock fields in the event's zone ----
function tzOffsetMs(tz, utcMs) {
  const f = new Intl.DateTimeFormat('en-US', { timeZone: tz, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit' });
  const p = Object.fromEntries(f.formatToParts(new Date(utcMs)).map(x => [x.type, x.value]));
  return Date.UTC(+p.year, +p.month - 1, +p.day, +p.hour, +p.minute, +p.second) - utcMs;
}
function wallToUtc(wall, tz) {
  if (!tz) return wall;
  let utc = wall - tzOffsetMs(tz, wall); const o2 = tzOffsetMs(tz, utc); if (utc + o2 !== wall) utc = wall - o2; return utc;
}
function knownTz(tz) { try { new Intl.DateTimeFormat('en-US', { timeZone: tz }); return true; } catch { return false; } }
// returns { wall, tz, allDay } ; tz null = UTC (value had Z) or floating
function parseDt(value, params, defaultTz) {
  if (params.VALUE === 'DATE' || /^\d{8}$/.test(value)) return { wall: Date.UTC(+value.slice(0, 4), +value.slice(4, 6) - 1, +value.slice(6, 8)), tz: null, allDay: true };
  const m = /^(\d{4})(\d\d)(\d\d)T(\d\d)(\d\d)(\d\d)?(Z?)$/.exec(value); if (!m) return null;
  const wall = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +(m[6] || 0));
  let tz = m[7] === 'Z' ? null : (params.TZID || defaultTz || null);
  if (tz && !knownTz(tz)) tz = defaultTz && knownTz(defaultTz) ? defaultTz : null;
  return { wall, tz, allDay: false };
}
const DAYS = ['SU', 'MO', 'TU', 'WE', 'TH', 'FR', 'SA'];
const unescape = s => s.replace(/\\n/gi, '\n').replace(/\\([,;\\])/g, '$1');

function parse(text) {
  const lines = text.replace(/\r\n?/g, '\n').replace(/\n[ \t]/g, '').split('\n');
  const events = []; let cur = null, calTz = null, inTz = 0;
  for (const line of lines) {
    if (line === 'BEGIN:VEVENT') { cur = { props: {}, exdates: [], attendees: [] }; continue; }
    if (line === 'END:VEVENT') { if (cur) events.push(cur); cur = null; continue; }
    if (line === 'BEGIN:VTIMEZONE') inTz++; if (line === 'END:VTIMEZONE') inTz--;
    const i = line.indexOf(':'); if (i < 0) continue;
    const head = line.slice(0, i), value = line.slice(i + 1);
    const [name, ...ps] = head.split(';'); const params = {}; for (const p of ps) { const j = p.indexOf('='); if (j > 0) params[p.slice(0, j).toUpperCase()] = p.slice(j + 1).replace(/^"|"$/g, ''); }
    if (!cur) { if (!inTz && name === 'X-WR-TIMEZONE') calTz = value; continue; }
    if (name === 'EXDATE') { for (const v of value.split(',')) { const d = parseDt(v, params, calTz); if (d) cur.exdates.push(d); } }
    else if (name === 'ATTENDEE') cur.attendees.push({ params, value });
    else cur.props[name] = { value, params };
  }
  return { events, calTz };
}

function parseRrule(s) {
  const r = {}; for (const part of s.split(';')) { const [k, v] = part.split('='); r[k] = v; }
  return { freq: r.FREQ, interval: +(r.INTERVAL || 1), count: r.COUNT ? +r.COUNT : null, until: r.UNTIL || null,
    byday: r.BYDAY ? r.BYDAY.split(',').map(x => { const m = /^([+-]?\d+)?([A-Z]{2})$/.exec(x); return { ord: m[1] ? +m[1] : 0, day: DAYS.indexOf(m[2]) }; }) : null,
    bymonthday: r.BYMONTHDAY ? r.BYMONTHDAY.split(',').map(Number) : null, wkst: r.WKST || 'MO' };
}
const DAY = 86400000;
// candidate wall-clock starts of a recurring event between winStart and winEnd (wall ms), inclusive of the rule's limits
function expand(startWall, rule, winStart, winEnd, untilWall) {
  const out = [], tod = startWall % DAY, d0 = startWall - tod;
  const push = w => { if (w >= startWall && w >= winStart - 31 * DAY && w <= winEnd) out.push(w); };
  const maxIter = 5000; let n = 0;
  if (rule.freq === 'DAILY') {
    const step = rule.interval * DAY; let w = startWall;
    if (winStart - 31 * DAY > w) w += Math.floor((winStart - 31 * DAY - w) / step) * step;
    for (; w <= winEnd && n < maxIter; w += step, n++) if (!rule.byday || rule.byday.some(b => b.day === new Date(w).getUTCDay())) push(w);
  } else if (rule.freq === 'WEEKLY') {
    const days = rule.byday ? rule.byday.map(b => b.day) : [new Date(startWall).getUTCDay()];
    const wkstart = d0 - ((new Date(d0).getUTCDay() - (rule.wkst === 'SU' ? 0 : 1) + 7) % 7) * DAY;
    const step = rule.interval * 7 * DAY; let w = wkstart;
    if (winStart - 31 * DAY > w) w += Math.floor((winStart - 31 * DAY - w) / step) * step;
    for (; w <= winEnd && n < maxIter; w += step, n++) for (const dd of days) { const c = w + ((dd - new Date(w).getUTCDay() + 7) % 7) * DAY + tod; push(c); }
  } else if (rule.freq === 'MONTHLY' || rule.freq === 'YEARLY') {
    const s = new Date(startWall); const months = rule.freq === 'YEARLY' ? 12 * rule.interval : rule.interval;
    for (let k = 0; n < maxIter; k++, n++) {
      const y = s.getUTCFullYear(), mo = s.getUTCMonth() + k * months; const first = Date.UTC(y, mo, 1);
      if (first > winEnd) break;
      const dim = new Date(Date.UTC(y, mo + 1, 0)).getUTCDate();
      let dayNums = [];
      if (rule.byday && rule.byday.length) for (const b of rule.byday) {
        if (b.ord === 0) { for (let d = 1; d <= dim; d++) if (new Date(Date.UTC(y, mo, d)).getUTCDay() === b.day) dayNums.push(d); }
        else if (b.ord > 0) { let c = 0; for (let d = 1; d <= dim; d++) if (new Date(Date.UTC(y, mo, d)).getUTCDay() === b.day && ++c === b.ord) dayNums.push(d); }
        else { let c = 0; for (let d = dim; d >= 1; d--) if (new Date(Date.UTC(y, mo, d)).getUTCDay() === b.day && ++c === -b.ord) dayNums.push(d); }
      } else if (rule.bymonthday) dayNums = rule.bymonthday.map(d => d < 0 ? dim + 1 + d : d).filter(d => d >= 1 && d <= dim);
      else { const d = s.getUTCDate(); if (d <= dim) dayNums = [d]; }
      if (rule.freq === 'YEARLY' && !(rule.byday || rule.bymonthday)) dayNums = (mo % 12) === s.getUTCMonth() ? [s.getUTCDate()] : [];
      for (const d of dayNums) push(Date.UTC(y, mo, d) + tod);
    }
  } else return [startWall];
  out.sort((a, b) => a - b);
  let res = out; if (untilWall !== null) res = res.filter(w => w <= untilWall);
  if (rule.count !== null) { // count is from the series start; need the first `count` occurrences overall
    const all = expand(startWall, { ...rule, count: null, until: null }, startWall, Math.max(winEnd, startWall), null);
    const allowed = new Set(all.slice(0, rule.count)); res = res.filter(w => allowed.has(w));
  }
  return res;
}

// instances overlapping [fromMs, toMs] (UTC ms). Returns [{ uid, title, start, end, location, description, url, status, transp, attendees:[{email, partstat, cn}], organizer, recurring }]
function instances(text, fromMs, toMs) {
  const { events, calTz } = parse(text);
  const overrides = new Map(); // uid -> Set of recurrence-id wall values replaced
  for (const e of events) if (e.props['RECURRENCE-ID']) { const d = parseDt(e.props['RECURRENCE-ID'].value, e.props['RECURRENCE-ID'].params, calTz); if (d) { if (!overrides.has(e.props.UID?.value)) overrides.set(e.props.UID?.value, new Set()); overrides.get(e.props.UID?.value).add(d.wall); } }
  const out = [];
  for (const e of events) {
    const P = e.props; if (!P.DTSTART) continue;
    const ds = parseDt(P.DTSTART.value, P.DTSTART.params, calTz); if (!ds || ds.allDay) continue;
    let durMs;
    if (P.DTEND) { const de = parseDt(P.DTEND.value, P.DTEND.params, calTz); durMs = de ? wallToUtc(de.wall, de.tz) - wallToUtc(ds.wall, ds.tz) : 3600000; }
    else if (P.DURATION) { const m = /P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?/.exec(P.DURATION.value) || []; durMs = ((+m[1] || 0) * 24 + (+m[2] || 0)) * 3600000 + (+m[3] || 0) * 60000; }
    else durMs = 3600000;
    const base = { uid: P.UID?.value || '', title: unescape(P.SUMMARY?.value || ''), location: unescape(P.LOCATION?.value || ''), description: unescape(P.DESCRIPTION?.value || ''), url: P.URL?.value || '',
      status: P.STATUS?.value || '', transp: P.TRANSP?.value || 'OPAQUE', organizer: (P.ORGANIZER?.value || '').replace(/^mailto:/i, '').toLowerCase(),
      attendees: e.attendees.map(a => ({ email: a.value.replace(/^mailto:/i, '').toLowerCase(), partstat: a.params.PARTSTAT || '', cn: a.params.CN || '' })), recurring: !!P.RRULE };
    const add = (startUtc, wall) => { const end = startUtc + durMs; if (end > fromMs && startUtc <= toMs) out.push({ ...base, start: startUtc, end, instance: wall }); };
    if (!P.RRULE) { add(wallToUtc(ds.wall, ds.tz), ds.wall); continue; }
    const rule = parseRrule(P.RRULE.value);
    let untilWall = null; if (rule.until) { const u = parseDt(rule.until, {}, null); if (u) untilWall = u.allDay ? u.wall + DAY : (u.tz === null && /Z$/.test(rule.until) ? u.wall + tzOffsetMs(ds.tz || 'UTC', u.wall) : u.wall); }
    const skip = new Set([...e.exdates.map(x => x.wall), ...(overrides.get(base.uid) || [])]);
    const toWall = ms => ms + (ds.tz ? tzOffsetMs(ds.tz, ms) : 0);
    for (const w of expand(ds.wall, rule, toWall(fromMs) - durMs, toWall(toMs), untilWall)) if (!skip.has(w)) add(wallToUtc(w, ds.tz), w);
  }
  out.sort((a, b) => a.start - b.start);
  return out;
}

module.exports = { fetchText, instances, parse };

if (require.main === module) { // node ics.js <url|file> [minutesAhead]
  const src = process.argv[2], mins = +(process.argv[3] || 60);
  const p = /^https?:/.test(src) ? fetchText(src) : Promise.resolve(require('fs').readFileSync(src, 'utf8'));
  p.then(t => { const now = Date.now(); for (const i of instances(t, now - 60000, now + mins * 60000)) console.log(new Date(i.start).toLocaleString(), '-', new Date(i.end).toLocaleTimeString(), '|', i.title, '|', /zoom\.us/i.test(i.location + i.description + i.url) ? 'zoom' : '', '|', i.attendees.length, 'attendees'); }).catch(e => { console.error(e.message); process.exit(1); });
}
