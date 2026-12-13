'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const { join } = require('node:path');
const { hostAllowsRefocus, gamepadAction } = require('./core.cjs');
const { recoverPage, repairUnfocusedPage } = require('./controller.cjs');

const host = (values = {}) => ({ type: 'a{sv}', data: [Object.fromEntries(Object.entries({
  AppId: 'ziggo-go', State: 'running', OverlayOpen: false, Idle: false, ...values,
}).map(([k, v]) => [k, { type: typeof v === 'boolean' ? 'b' : 's', data: v }]))] });
test('recovery only owns the running web app, never the host menu/idle', () => {
  assert.equal(hostAllowsRefocus(host(), 'ziggo-go'), true);
  for (const values of [{ OverlayOpen: true }, { Idle: true }, { State: 'launcher' }, { State: 'launching' }, { AppId: 'moonlight' }, { AppId: '' }])
    assert.equal(hostAllowsRefocus(host(values), 'ziggo-go'), false);
  for (const missing of ['Idle', 'OverlayOpen', 'State', 'AppId']) {
    const p = host(); delete p.data[0][missing]; assert.equal(hostAllowsRefocus(p, 'ziggo-go'), false);
  }
  assert.equal(hostAllowsRefocus(null, 'ziggo-go'), false);
  const p = host(); p.data[0].OverlayOpen.data = 'false'; assert.equal(hostAllowsRefocus(p, 'ziggo-go'), false);
  assert.equal(hostAllowsRefocus(host(), ''), false);
  assert.equal(hostAllowsRefocus(host(), 'other-web'), false);
});
test('Triangle/Y requests recovery but Guide remains reserved', () => {
  const buttons = Array.from({ length: 17 }, () => ({ pressed: false }));
  buttons[3].pressed = true; assert.equal(gamepadAction({ buttons }), 'refocus');
  buttons[16].pressed = true; assert.equal(gamepadAction({ buttons }), null);
});
test('recovery sends only a trusted Tab, never Enter or a click', async () => {
  const calls = [], cdp = { send: async (...args) => { calls.push(args); return {}; } };
  assert.equal(await recoverPage(cdp, 'page', async () => true), true);
  assert.deepEqual(calls.map(c => c[0]), ['Page.bringToFront', 'Input.dispatchKeyEvent', 'Input.dispatchKeyEvent']);
  assert.deepEqual(calls.slice(1).map(c => [c[1].type, c[1].key, c[1].windowsVirtualKeyCode]), [['keyDown', 'Tab', 9], ['keyUp', 'Tab', 9]]);
  assert.ok(calls.every(c => c[2] === 'page'));
});
test('a denied recovery cannot steal launcher/other-app focus', async () => {
  let calls = 0;
  assert.equal(await recoverPage({ send: async () => { calls++; } }, 'page', async () => false), false);
  assert.equal(calls, 0);
});
test('focus watchdog leaves focused/hidden pages alone', async () => {
  let guard = 0;
  const cdp = { send: async method => { assert.equal(method, 'Runtime.evaluate'); return { result: { value: false } }; } };
  assert.equal(await repairUnfocusedPage(cdp, 'page', async () => { guard++; return true; }), false);
  assert.equal(guard, 0);
});
test('focus watchdog repairs content-focus loss only after host approval', async () => {
  const calls = [], cdp = { send: async (m, p) => { calls.push([m, p]); return { result: { value: true } }; } };
  assert.equal(await repairUnfocusedPage(cdp, 'page', async () => true), true);
  assert.equal(calls.length, 4);
  calls.length = 0;
  assert.equal(await repairUnfocusedPage(cdp, 'page', async () => false), false);
  assert.equal(calls.length, 1);
});

// A small DOM/clock harness runs the actual page agent, not a second copy of
// its state machine. The browser-input binding emulates an approved native Tab.
function pageHarness() {
  let now = 100, focused = true;
  const listeners = {}, timeouts = [], frames = [], actions = [], intervals = [];
  let doc;
  class Element {
    constructor(tag, x = 0) { this.tagName = tag; this.x = x; this.isConnected = true; this.style = {}; this.attrs = {}; this.focusCount = 0; }
    getAttribute(k) { return this.attrs[k] ?? null; }
    setAttribute(k, v) { this.attrs[k] = v; }
    hasAttribute(k) { return k in this.attrs; }
    getRootNode() { return doc; }
    getBoundingClientRect() { const r = { x: this.x, y: 30, width: 100, height: 60, left: this.x, top: 30, right: this.x + 100, bottom: 90 }; r.toJSON = () => ({ ...r, toJSON: undefined }); return r; }
    matches(s) {
      if (s.includes('aria-modal') || s.includes('type=range')) return false;
      if (s.includes('[tabindex]')) return this.tagName === 'BUTTON' || this.attrs.role === 'button';
      return s.split(',').includes(this.tagName.toLowerCase());
    }
    focus() { this.focusCount++; doc.activeElement = this; }
    blur() { doc.activeElement = doc.body; }
    append(e) { e.parentElement = this; e.isConnected = true; }
    dispatchEvent() {}
  }
  const body = new Element('BODY');
  const first = new Element('FLT-SEMANTICS', 20); first.attrs.role = 'button'; first.parentElement = body;
  const second = new Element('BUTTON', 200); second.parentElement = body;
  let nodes = [body, first, second], pad = null;
  doc = { body, documentElement: body, activeElement: body, hidden: false, visibilityState: 'visible',
    hasFocus: () => focused, querySelectorAll: () => nodes.filter(e => e.isConnected), createElement: tag => new Element(tag.toUpperCase()) };
  const key = (k, trusted = true) => {
    const event = { key: k, isTrusted: trusted, composedPath: () => [doc.activeElement], preventDefault() {}, stopImmediatePropagation() {} };
    for (const fn of listeners.keydown || []) fn(event);
  };
  const context = vm.createContext({ document: doc, location: { protocol: 'https:' }, history: { length: 1 }, innerWidth: 800, innerHeight: 600,
    performance: { now: () => now }, navigator: { getGamepads: () => pad ? [pad] : [] },
    getComputedStyle: () => ({ display: 'block', visibility: 'visible' }), MutationObserver: class { observe() {} }, MouseEvent: class {},
    addEventListener: (name, fn) => (listeners[name] ||= []).push(fn),
    setInterval: fn => { intervals.push(fn); return intervals.length; },
    setTimeout: (fn, ms) => timeouts.push({ fn, at: now + ms }), requestAnimationFrame: fn => frames.push(fn),
    __theatreTvInput: json => {
      const a = JSON.parse(json); actions.push(a);
      if (a.type === 'refocus') { focused = true; doc.activeElement = nodes.find(e => e !== body && e.isConnected) || body; key('Tab'); }
    },
  });
  for (const name of ['core.cjs', 'page.js']) vm.runInContext(fs.readFileSync(join(__dirname, name), 'utf8'), context);
  function advance(ms) {
    now += ms;
    for (let i = timeouts.length - 1; i >= 0; i--) if (timeouts[i].at <= now) { const [t] = timeouts.splice(i, 1); t.fn(); }
  }
  function frame() { const f = frames.shift(); if (f) f(now); }
  return { first, second, actions, key, advance, frame,
    snapshot: () => context.TheatreTVNavigation.snapshot(),
    emit: name => { for (const fn of listeners[name] || []) fn({}); },
    focus: value => { focused = value; },
    pad: button => { const buttons = Array.from({ length: 17 }, () => ({ pressed: false })); if (button !== null) buttons[button].pressed = true; pad = { connected: true, axes: [0, 0], buttons }; },
    empty: () => { nodes = [body]; }, restore: () => { nodes = [body, first, second]; },
  };
}
test('the first direction primes Flutter without a physical keyboard Tab', () => {
  const h = pageHarness(); h.key('ArrowRight'); h.advance(260);
  assert.ok(h.actions.some(a => a.type === 'refocus'));
  assert.equal(h.snapshot().keyboardPrimed, true);
  assert.equal(h.snapshot().rect.x, 20);
  assert.ok(h.first.focusCount > 0, 'native Flutter semantics focus is synchronized');
  h.key('ArrowRight'); assert.equal(h.snapshot().rect.x, 200);
  assert.ok(!h.actions.some(a => a.type === 'click'));
});
test('replaced focus targets recover rather than leaving a stale selection', () => {
  const h = pageHarness(); h.key('ArrowRight'); h.advance(260); h.key('ArrowRight');
  h.second.isConnected = false; h.advance(1100); h.key('ArrowLeft'); h.advance(260);
  assert.equal(h.snapshot().rect.x, 20);
  assert.equal(h.actions.filter(a => a.type === 'refocus').length, 2);
});
test('empty/loading semantics can be navigated when controls appear later', () => {
  const h = pageHarness(); h.empty(); h.key('ArrowDown'); h.advance(260);
  h.restore(); h.advance(1100); h.key('ArrowDown');
  assert.equal(h.snapshot().rect.x, 20);
});
test('Triangle can request recovery even while the document lacks focus', () => {
  const h = pageHarness(); h.focus(false); h.emit('blur'); h.pad(null); h.frame();
  h.advance(40); h.pad(3); h.frame(); h.advance(260);
  assert.ok(h.actions.some(a => a.type === 'refocus'));
  assert.equal(h.snapshot().focused, true);
  assert.equal(h.snapshot().rect.x, 20);
  assert.equal(h.snapshot().padArmed, false, 'require release after recovery');
});
test('Back/bfcache restore re-primes rather than requiring manual Tab', () => {
  const h = pageHarness(); h.key('ArrowRight'); h.advance(1200); h.emit('pageshow');
  assert.equal(h.snapshot().keyboardPrimed, false);
  h.key('ArrowRight'); h.advance(260); assert.equal(h.snapshot().rect.x, 20);
});
test('runner builds a kiosk browser with its own profile and app id', () => {
  const { browserArgv } = require('./controller.cjs');
  const os = require('node:os');
  const data = fs.mkdtempSync(join(os.tmpdir(), 'htl-web-'));
  const argv = browserArgv({ HTL_WEB_APP_ID: 'news', HTL_WEB_URL: 'https://example.org/', HTL_WEB_BROWSER: '/bin/chromium', XDG_DATA_HOME: data }, ['--use-angle=gl']);
  assert.equal(argv[0], '/bin/chromium');
  assert.equal(argv.at(-1), 'https://example.org/');
  assert.ok(argv.includes('--class=news') && argv.includes('--kiosk') && argv.includes('--use-angle=gl'));
  assert.ok(argv.includes(`--user-data-dir=${join(data, 'home-theatre', 'news')}`));
  assert.equal(fs.statSync(join(data, 'home-theatre', 'news')).mode & 0o777, 0o700);
  assert.throws(() => browserArgv({ HTL_WEB_APP_ID: 'x', HTL_WEB_URL: 'u', HTL_WEB_BROWSER: 'b', HTL_WEB_PROFILE: '../x', XDG_DATA_HOME: data }, []));
  assert.throws(() => browserArgv({ HTL_WEB_URL: 'u' }, []));
});
test('theme falls back for anything that is not a colour or a sane number', () => {
  const { theme } = require('./core.cjs');
  assert.deepEqual(theme('{"ring":"#ffffff","width":3,"offset":5,"radius":16,"ms":200}'), { ring: '#ffffff', width: 3, offset: 5, radius: 16, ms: 200 });
  assert.equal(theme('{"ring":"red;display:none"}').ring, '#ece9e9');
  assert.equal(theme('not json').width, 4);
  assert.equal(theme({ width: -1 }).width, 4);
});
