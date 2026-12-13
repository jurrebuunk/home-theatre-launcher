/* Pure navigation rules; shared by the page agent and Node's tests. */
(function (root) {
  'use strict';
  const directions = new Set(['left', 'right', 'up', 'down']);
  function nextIndex(current, candidates, direction) {
    if (!directions.has(direction)) return -1;
    const horizontal = direction === 'left' || direction === 'right';
    const sign = direction === 'left' || direction === 'up' ? -1 : 1;
    const cx = current.x + current.width / 2, cy = current.y + current.height / 2;
    let best = -1, score = Infinity;
    candidates.forEach((r, i) => {
      const x = r.x + r.width / 2, y = r.y + r.height / 2;
      const forward = sign * (horizontal ? x - cx : y - cy);
      // Flutter exposes both an editing input and its semantics proxy a few
      // pixels apart. Do not bounce between two versions of the same field.
      if (forward < 8) return;
      const cross = Math.abs(horizontal ? y - cy : x - cx);
      const overlap = horizontal
        ? Math.min(current.y + current.height, r.y + r.height) - Math.max(current.y, r.y)
        : Math.min(current.x + current.width, r.x + r.width) - Math.max(current.x, r.x);
      // Prefer the same row/column, then distance; no DOM-order tab carousel.
      const value = (overlap > 1 ? 0 : 100000) + forward + cross * 2.5;
      if (value < score) { best = i; score = value; }
    });
    return best;
  }
  function gamepadAction(pad) {
    const b = i => !!pad.buttons?.[i]?.pressed;
    if (b(16)) return null; // Guide/PS belongs exclusively to the launcher.
    if (b(3)) return 'refocus'; // Triangle/Y: keyboard-free Tab/focus recovery.
    if (b(1)) return 'back';
    if (b(0)) return 'activate';
    let x = Number(pad.axes?.[0] || 0), y = Number(pad.axes?.[1] || 0);
    if (b(14)) x = -1; else if (b(15)) x = 1;
    if (b(12)) y = -1; else if (b(13)) y = 1;
    if (Math.max(Math.abs(x), Math.abs(y)) < 0.55) return null;
    return Math.abs(x) > Math.abs(y) ? (x < 0 ? 'left' : 'right') : (y < 0 ? 'up' : 'down');
  }
  class Repeater {
    constructor() { this.action = null; this.next = 0; }
    step(action, now) {
      if (!action) { this.action = null; return null; }
      if (action !== this.action) { this.action = action; this.next = now + 380; return action; }
      if (directions.has(action) && now >= this.next) { this.next = now + 140; return action; }
      return null;
    }
  }
  function validAction(a) {
    return !!a && (a.type === 'refocus' || (a.type === 'click' && Number.isFinite(a.x) && Number.isFinite(a.y)
      && a.x >= 0 && a.y >= 0 && a.x < 16384 && a.y < 16384)
      || (a.type === 'key' && ['Escape', 'ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(a.key)));
  }
  // Only the launcher's running, uncovered web app may take focus back.
  function hostAllowsRefocus(reply, appId) {
    const p = reply?.type === 'a{sv}' && reply.data?.[0];
    return !!appId && p?.AppId?.type === 's' && p.AppId.data === appId
      && p?.State?.type === 's' && p.State.data === 'running'
      && p?.OverlayOpen?.type === 'b' && p.OverlayOpen.data === false
      && p?.Idle?.type === 'b' && p.Idle.data === false;
  }
  // The launcher's focus look (appearance.colors.focusRing, focus.ring/offset,
  // radius.card, motion.focus, uiScale), checked before it reaches a page.
  const defaultTheme = { ring: '#ece9e9', width: 4, offset: 6, radius: 20, ms: 180 };
  function theme(value) {
    let t = {};
    try { t = typeof value === 'string' ? JSON.parse(value) : (value || {}); } catch { t = {}; }
    const num = (v, d, max) => Number.isFinite(v) && v >= 0 && v <= max ? v : d;
    return {
      ring: typeof t.ring === 'string' && /^#[0-9a-fA-F]{6}$/.test(t.ring) ? t.ring : defaultTheme.ring,
      width: num(t.width, defaultTheme.width, 32), offset: num(t.offset, defaultTheme.offset, 64),
      radius: num(t.radius, defaultTheme.radius, 200), ms: num(t.ms, defaultTheme.ms, 2000),
    };
  }
  const api = { theme, nextIndex, gamepadAction, Repeater, validAction, hostAllowsRefocus };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.TheatreTvNavCore = api;
})(globalThis);
