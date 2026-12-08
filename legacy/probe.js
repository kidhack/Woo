#!/usr/bin/env node
// Wooting 80HE+ light bar probe (macOS). Thin CLI over wootbar.js. Every write is RAM-only (save=0).
//
//   node probe.js --read                    active slot, bar colors, rendered frame, profile summary
//   node probe.js --paint RRGGBB [secs]     whole bar one color, hold, then reset to inherit-global
//   node probe.js --alert RRGGBB start end [secs]
//                                           solid layer over the global animation (inheritGlobal=1), hold, reset
//   node probe.js --reset                   inherit-global reset (what Wootility sends for an untouched bar)
//
// Findings on the 80HE+ (firmware as of 2026-12-05):
//   - feature commands answer on report id 0; bar has 10 LEDs, index 0 = top, 9 = bottom
//   - solid layers and the global layers render from a RAM upload
//   - the slot's Light Indicator layers (data-subscription driven) render BLACK from a RAM upload,
//     so do not re-upload a stored slot profile; use inheritGlobal=1 + your own layers instead.
//     Replug the keyboard or re-apply in Wootility to get the stored Light Indicator layers back.
'use strict';
const W = require('./wootbar');

const args = process.argv.slice(2);
const has = f => args.includes(f);
const arg = (f, i, d) => { const k = args.indexOf(f); return k >= 0 && args[k + i] !== undefined ? args[k + i] : d; };
const color = s => { const c = parseInt(s, 16); return [c >> 16 & 255, c >> 8 & 255, c & 255]; };

const bar = new W.Bar(m => console.log('   ' + m));
console.log(`device: ${bar.info.product} pid=${bar.info.productId.toString(16)} interface=${bar.info.interface}`);
const slot = bar.activeSlot();
if (slot === null) { console.log('could not read the active profile; stopping before any write'); process.exit(1); }

function state(label) {
  console.log(`\n== ${label} ==`);
  console.log(`  active profile slot: ${slot + 1} (0-based ${slot})`);
  console.log(`  bar colors: ${W.fmtColors(bar.colors())}`);
}
function hold(secs) { for (let t = 0; t < secs; t += 1) { W.sleep(1000); console.log(`  bar: ${W.fmtColors(bar.colors())}`); } }

try {
  state('before');
  if (has('--read')) {
    const r = bar.rendered(); if (r) console.log(`  rendered frame: ${r.length} RGB565 words; last ${W.BAR_LEDS}: ${W.fmtColors(r.slice(-W.BAR_LEDS).map(W.rgb565))}`);
    const g = bar.globalProfile(), s = bar.storedProfile(slot);
    console.log(`  global profile: ${g ? W.profileLayers(g, 1).length + ' layers' : 'n/a'}`);
    if (s) { const f = W.profileFlags(s); console.log(`  stored slot profile: enabled=${f.enabled} inheritGlobal=${f.inherits} brightness=${f.brightness} layers=${W.profileLayers(s, 2).length}`); }
  } else if (has('--reset')) {
    console.log('\n== reset to inherit-global =='); bar.reset(slot); W.sleep(300); state('after');
  } else if (has('--paint')) {
    const c = color(arg('--paint', 1, 'ff0000')), secs = parseFloat(arg('--paint', 2, '3'));
    console.log(`\n== paint whole bar #${arg('--paint', 1, 'ff0000')} for ${secs}s ==`);
    bar.upload(slot, { layers: [W.solidLayer(c, 0, W.BAR_LEDS - 1)] }); hold(secs);
    console.log('\n== reset =='); bar.reset(slot); W.sleep(300); state('after');
  } else if (has('--alert')) {
    const c = color(arg('--alert', 1, 'ff0000')), s0 = +arg('--alert', 2, 7), e0 = +arg('--alert', 3, 9), secs = parseFloat(arg('--alert', 4, '3'));
    console.log(`\n== alert #${arg('--alert', 1, 'ff0000')} on LEDs ${s0}-${e0} over global animation for ${secs}s ==`);
    bar.upload(slot, { layers: [W.solidLayer(c, s0, e0)], inheritGlobal: true }); hold(secs);
    console.log('\n== reset =='); bar.reset(slot); W.sleep(300); state('after');
  } else {
    console.log('\nusage: see header of probe.js');
  }
} finally { bar.close(); }
