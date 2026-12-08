// wootbar.js - Wooting 80HE+ light bar control over the 0xFF55 HID interface (macOS, node-hid).
// Protocol ported from remy33/WootingLangBar (reverse engineered; unofficial). All uploads use
// Wootility's "set LED bar profile" output report (cmd 32) with save=0: RAM only, flash untouched.
'use strict';
const HID = require('node-hid');

const VENDOR = 0x31e3, CONTROL_PAGE = 0xff55;
const CMD = { GET_PROFILE: 11, ACTIVATE_PROFILE: 23, SET_LEDBAR: 32, GET_LEDBAR_PROFILE: 66,
              GET_GLOBAL_LEDBAR: 67, GET_LEDBAR_COLORS: 68, GET_RENDERED: 74 };
const STATUS_OK = 0x88, BAR_LEDS = 10;

const sleep = ms => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
const hex = a => Array.from(a, b => b.toString(16).padStart(2, '0')).join(' ');

// ---------- minimal protobuf wire format ----------
const P = {
  raw(v) { const o = []; do { let b = v & 0x7f; v = Math.floor(v / 128); o.push(v ? b | 0x80 : b); } while (v); return o; },
  varint(f, v) { return [f << 3, ...P.raw(v)]; },
  len(f, bytes) { return [(f << 3) | 2, ...P.raw(bytes.length), ...bytes]; },
  *fields(m) {
    let i = 0;
    const rv = () => { let v = 0, s = 0; while (i < m.length) { const b = m[i++]; v += (b & 0x7f) * 2 ** s; if (!(b & 0x80)) break; s += 7; } return v; };
    while (i < m.length) {
      const tag = rv(), f = tag >> 3, w = tag & 7;
      if (w === 0) yield { f, w, v: rv() };
      else if (w === 2) { const n = Math.min(rv(), m.length - i); yield { f, w, b: m.slice(i, i + n) }; i += n; }
      else if (w === 1) { i += 8; yield { f, w }; }
      else if (w === 5) { yield { f, w, v: m[i] | (m[i+1] << 8) | (m[i+2] << 16) | (m[i+3] * 2 ** 24) }; i += 4; }
      else return;
    }
  },
};

class Bar {
  constructor(log = () => {}) {
    const d = HID.devices().find(x => x.vendorId === VENDOR && x.usagePage === CONTROL_PAGE && x.usage === 1);
    if (!d) throw new Error('no Wooting 0xFF55 control interface found');
    this.info = d; this.log = log;
    this.dev = new HID.HID(d.path);
    this.featureId = null; // 0 on macOS for the 80HE+ (probed on first command)
  }
  close() { this.dev.close(); }

  command(cmd, b4 = 0, b5 = 0, b6 = 0, b7 = 0) {
    for (let i = 0; i < 32 && this.dev.readTimeout(1).length; i++) {}
    const ids = this.featureId === null ? [0, 1] : [this.featureId];
    for (const id of ids) {
      try { this.dev.sendFeatureReport([id, 0xd1, 0xda, cmd, b4, b5, b6, b7]); } catch (e) { this.log(`feature id ${id}: ${e.message}`); continue; }
      const deadline = Date.now() + 800;
      while (Date.now() < deadline) {
        const r = this.dev.readTimeout(50);
        if (!r.length) continue;
        const off = (r[0] === 0xd1 && r[1] === 0xda) ? 0 : (r[1] === 0xd1 && r[2] === 0xda ? 1 : -1);
        if (off < 0 || r[off + 2] !== cmd) continue;
        this.featureId = id;
        const status = r[off + 3], len = r[off + 4] | (r[off + 5] << 8);
        return { status, body: Array.from(r.slice(off + 6, off + 6 + len)), raw: hex(r.slice(0, Math.min(r.length, 24))) };
      }
    }
    return null;
  }
  body(cmd, ...args) {
    const r = this.command(cmd, ...args);
    if (!r) { this.log(`cmd ${cmd}: no reply`); return null; }
    if (r.status !== STATUS_OK) { this.log(`cmd ${cmd}: status 0x${r.status.toString(16)} (${r.raw})`); return null; }
    return r.body;
  }

  // Output report: [id, D1, DA, cmd, options, lenLo, lenHi, body...]; report id chosen by size.
  sendProfileReport(cmd, slot, save, bodyBytes) {
    const options = (save ? 1 : 0) | ((slot & 31) << 1);
    const payload = [0xd1, 0xda, cmd, options, bodyBytes.length & 255, bodyBytes.length >> 8, ...bodyBytes];
    const n = payload.length;
    const [id, size] = n <= 32 ? [1, 32] : n <= 62 ? [2, 62] : n <= 254 ? [3, 254] : n <= 510 ? [4, 510] : n <= 1022 ? [5, 1022] : [6, 2046];
    if (n > 2046) throw new Error('profile too large');
    const buf = new Array(size + 1).fill(0);
    buf[0] = id; payload.forEach((b, i) => buf[i + 1] = b);
    const wrote = this.dev.write(buf);
    this.log(`wrote ${wrote} bytes, report id ${id}: ${hex(buf.slice(0, Math.min(n + 1, 40)))}${n + 1 > 40 ? ' …' : ''}`);
    return wrote;
  }

  // ----- reads -----
  activeSlot() { const b = this.body(CMD.GET_PROFILE); return b && b.length ? b[0] : null; }
  activateSlot(slot) { const r = this.command(CMD.ACTIVATE_PROFILE, slot); return !!r && r.status === STATUS_OK; }
  storedProfile(slot) { return this.body(CMD.GET_LEDBAR_PROFILE, slot, 0, 0, 0); }
  globalProfile() { return this.body(CMD.GET_GLOBAL_LEDBAR); }
  colors() {
    const b = this.body(CMD.GET_LEDBAR_COLORS);
    if (!b) return null;
    const out = [];
    for (const f of P.fields(b)) if (f.f === 1 && f.w === 2) {
      let r = 0, g = 0, bl = 0;
      for (const g2 of P.fields(f.b)) { if (g2.f === 1) r = g2.v; else if (g2.f === 2) g = g2.v; else if (g2.f === 3) bl = g2.v; }
      out.push([r & 255, g & 255, bl & 255]);
    }
    return out;
  }
  rendered() {
    const b = this.body(CMD.GET_RENDERED);
    if (!b) return null;
    const words = []; for (let i = 0; i + 1 < b.length; i += 2) words.push(b[i] | (b[i + 1] << 8));
    return words;
  }

  // ----- writes (RAM only) -----
  /** Upload a LEDBarProfile: `layers` are raw LEDBarEffectLayer messages (bottom first). */
  upload(slot, { layers = [], inheritGlobal = false, brightness = null } = {}) {
    const parts = [...P.varint(1, 1)];
    for (const l of layers) parts.push(...P.len(2, l));
    parts.push(...P.varint(3, inheritGlobal ? 1 : 0));
    if (brightness !== null) parts.push(...P.varint(4, brightness));
    return this.sendProfileReport(CMD.SET_LEDBAR, slot, false, parts);
  }
  /** Firmware default: no layers, inherit the global bar. */
  reset(slot) { return this.upload(slot, { inheritGlobal: true }); }
}

// ----- layer builders -----
const argb = (r, g, b) => 0xff000000 + (r << 16) + (g << 8) + b;
function solidLayer([r, g, b], start, end) {
  const canvas = [...P.varint(1, start), ...P.varint(2, end)];           // LightbarCanvas {start,end}
  return P.len(6, [...P.varint(1, argb(r, g, b)), ...P.len(2, canvas)]); // LEDBarEffectLayer.solid {colour, lightbar}
}
function profileLayers(profileBytes, field) { const out = []; for (const f of P.fields(profileBytes)) if (f.f === field && f.w === 2) out.push(f.b); return out; }
function profileFlags(stored) {
  let enabled = false, inherits = false, brightness = null;
  for (const f of P.fields(stored)) { if (f.w !== 0) continue; if (f.f === 1) enabled = !!f.v; else if (f.f === 3) inherits = !!f.v; else if (f.f === 4) brightness = f.v; }
  return { enabled, inherits, brightness };
}

const fmtColors = cs => cs ? cs.map(c => '#' + c.map(x => x.toString(16).padStart(2, '0')).join('')).join(' ') : 'n/a';
const rgb565 = v => { const r = (v & 0xf800) >> 8, g = (v & 0x7e0) >> 3, b = (v & 0x1f) << 3; return [r ? r + 7 : 0, g ? g + 3 : 0, b ? b + 7 : 0]; };

module.exports = { Bar, P, CMD, BAR_LEDS, solidLayer, profileLayers, profileFlags, fmtColors, rgb565, sleep, hex };
