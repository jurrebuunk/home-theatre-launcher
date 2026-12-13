'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { PassThrough } = require('node:stream');
const { nextIndex, gamepadAction, Repeater, validAction } = require('./core.cjs');
const { CdpPipe } = require('./controller.cjs');
const rect = (x, y, width = 100, height = 60) => ({ x, y, width, height });

test('spatial movement follows geometry rather than DOM order', () => {
  assert.equal(nextIndex(rect(0, 0), [rect(0, 90), rect(150, 0)], 'right'), 1);
  assert.equal(nextIndex(rect(150, 0), [rect(300, 0), rect(0, 0)], 'left'), 1);
  assert.equal(nextIndex(rect(0, 0), [rect(0, 90), rect(150, 0)], 'down'), 0);
});
test('near-overlapping Flutter editing and semantics inputs are not separate steps', () => {
  assert.equal(nextIndex(rect(0, 0), [rect(0, 3), rect(0, 80)], 'down'), 1);
});
test('same row wins over a nearby diagonal', () => {
  assert.equal(nextIndex(rect(0, 0), [rect(120, 100), rect(300, 0)], 'right'), 1);
});
test('no wrap to backwards or identical controls', () => {
  assert.equal(nextIndex(rect(0, 0), [rect(-150, 0), rect(0, 0)], 'right'), -1);
  assert.equal(nextIndex(rect(0, 0), [rect(150, 0)], 'bogus'), -1);
});
test('D-pad and dominant analogue axis map to four directions', () => {
  const buttons = Array.from({ length: 17 }, () => ({ pressed: false }));
  buttons[12].pressed = true;
  assert.equal(gamepadAction({ buttons, axes: [0, 0] }), 'up');
  assert.equal(gamepadAction({ axes: [0.9, 0.2] }), 'right');
  assert.equal(gamepadAction({ axes: [0.1, -0.9] }), 'up');
  assert.equal(gamepadAction({ axes: [0.3, 0.2] }), null);
});
test('Cross/A and Circle/B work, Guide remains reserved', () => {
  const b = Array.from({ length: 17 }, () => ({ pressed: false }));
  b[0].pressed = true; assert.equal(gamepadAction({ buttons: b }), 'activate');
  b[1].pressed = true; assert.equal(gamepadAction({ buttons: b }), 'back');
  b[16].pressed = true; assert.equal(gamepadAction({ buttons: b }), null);
});
test('directional repeat is bounded and resets after neutral', () => {
  const r = new Repeater();
  assert.equal(r.step('right', 0), 'right');
  assert.equal(r.step('right', 100), null);
  assert.equal(r.step('right', 380), 'right');
  assert.equal(r.step('right', 400), null);
  assert.equal(r.step('right', 520), 'right');
  r.step(null, 530); assert.equal(r.step('right', 540), 'right');
});
test('held activation and back never auto-repeat', () => {
  for (const action of ['activate', 'back', 'refocus']) {
    const r = new Repeater();
    assert.equal(r.step(action, 0), action);
    assert.equal(r.step(action, 1000), null);
  }
});
test('bridge accepts only bounded pointer coordinates and allowed keys', () => {
  assert.ok(validAction({ type: 'click', x: 100, y: 200 }));
  assert.ok(validAction({ type: 'key', key: 'Escape' }));
  assert.ok(validAction({ type: 'refocus' }));
  for (const a of [null, {}, { type: 'click', x: NaN, y: 1 }, { type: 'click', x: -1, y: 0 },
    { type: 'click', x: 20000, y: 0 }, { type: 'eval', source: 'anything' }, { type: 'key', key: 'F12' }]) assert.ok(!validAction(a));
});
test('private CDP pipe handles split and combined null-delimited messages', async () => {
  const input = new PassThrough(), output = new PassThrough();
  const cdp = new CdpPipe(input, output); let wire = '';
  input.on('data', d => { wire += d; });
  const reply = cdp.send('Test.method', { safe: true });
  assert.equal(JSON.parse(wire.slice(0, -1)).method, 'Test.method');
  let events = 0; cdp.on('Test.event', () => events++);
  output.write('{"id":1,"result":');
  output.write('{"ok":true}}\0{"method":"Test.event","params":{}}\0');
  assert.deepEqual(await reply, { ok: true }); assert.equal(events, 1);
  input.destroy(); output.destroy();
});
test('closing the private pipe rejects pending commands', async () => {
  const input = new PassThrough(), output = new PassThrough(), cdp = new CdpPipe(input, output);
  const p = cdp.send('Test.pending'); output.destroy();
  await assert.rejects(p, /Browser closed/); input.destroy();
});
