/* Local accessibility/navigation aid. No requests, credentials or DRM access. */
(() => {
  'use strict';
  if (!/^https?:$/.test(location.protocol) || globalThis.TheatreTVNavigation) return;
  const core = globalThis.TheatreTvNavCore;
  const selector = 'button,a[href],input:not([type=hidden]),textarea,select,[role=button],[role=link],[role=tab],[role=menuitem],[role=checkbox],[role=radio],[role=switch],[role=slider],[tabindex]';
  const containers = new Set(['application', 'region', 'group', 'dialog', 'alertdialog', 'main', 'list', 'grid', 'navigation']);
  let current = null, ring = null, navigationMode = false, cache = [], dirty = true, cacheTime = 0;
  let padArmed = false, paused = true, lastPadTime = 0, ignorePointerUntil = 0;
  let keyboardPrimed = false, recoveryUntil = 0, nextRecovery = 0;
  const repeat = new core.Repeater(), nativeKeys = new Map(), observers = new WeakSet();
  const parent = e => e?.parentElement || e?.getRootNode?.().host || null;
  function elements() {
    if (!dirty && performance.now() - cacheTime < 1500) return cache;
    const roots = [document], result = [];
    for (let i = 0; i < roots.length; i++) {
      const root = roots[i];
      if (!observers.has(root)) {
        new MutationObserver(() => { dirty = true; }).observe(root, { subtree: true, childList: true,
          attributes: true, attributeFilter: ['aria-hidden', 'aria-disabled', 'aria-label', 'hidden', 'inert', 'role', 'tabindex'] });
        observers.add(root);
      }
      for (const e of root.querySelectorAll('*')) {
        if (e === ring) continue;
        result.push(e);
        if (e.shadowRoot) roots.push(e.shadowRoot);
      }
    }
    cache = result; dirty = false; cacheTime = performance.now(); return cache;
  }
  function visible(e) {
    if (!e?.isConnected || e.disabled || e.getAttribute('aria-disabled') === 'true') return false;
    for (let p = e; p; p = parent(p)) {
      if (p.hidden || p.inert || p.getAttribute('aria-hidden') === 'true') return false;
      const s = getComputedStyle(p);
      if (s.display === 'none' || s.visibility === 'hidden') return false;
    }
    const r = e.getBoundingClientRect();
    return r.width > 3 && r.height > 3 && r.right > 0 && r.bottom > 0 && r.left < innerWidth && r.top < innerHeight;
  }
  function inside(e, scope) {
    for (let p = e; p; p = parent(p)) if (p === scope) return true;
    return false;
  }
  function targets() {
    const all = elements();
    // The provider's consent panel is a region, not always an ARIA dialog.
    const scopes = all.filter(e => e.matches('[aria-modal=true],[role=dialog],[role=alertdialog],dialog[open],#onetrust-banner-sdk,#onetrust-pc-sdk') && visible(e));
    const scope = scopes.at(-1);
    const list = all.filter(e => {
      if (!e.matches(selector) || containers.has(e.getAttribute('role'))
        || e.tagName === 'FLT-SEMANTICS-PLACEHOLDER' || !visible(e) || (scope && !inside(e, scope))) return false;
      const r = e.getBoundingClientRect();
      // Flutter's route wrappers can inherit a button label while covering
      // the whole viewport. They are not the actual interactive leaf.
      return e.matches('input,textarea,select') || r.width * r.height < innerWidth * innerHeight * 0.55;
    });
    const members = new Set(list), ancestors = new Set();
    for (const e of list) for (let p = parent(e); p; p = parent(p)) if (members.has(p)) ancestors.add(p);
    return list.filter(e => !ancestors.has(e));
  }
  function active() {
    let e = document.activeElement;
    while (e?.shadowRoot?.activeElement) e = e.shadowRoot.activeElement;
    return e;
  }
  function editing(e = active()) {
    return !!e && (e.isContentEditable || e.tagName === 'TEXTAREA'
      || (e.tagName === 'INPUT' && !['button', 'submit', 'reset', 'checkbox', 'radio', 'range', 'file', 'color'].includes(e.type)));
  }
  // The launcher's focus ring (FocusFrame.qml): drawn outside the element at
  // focus.offset, focus.ring wide, its corners following the element's own;
  // it glides to the next target over motion.focus like focus in the menus.
  const look = core.theme(globalThis.TheatreTvNavTheme);
  let ringShown = false;
  function ensureRing() {
    if (ring?.isConnected) return;
    ring = document.createElement('div'); ring.id = 'theatre-tv-focus';
    ring.setAttribute('aria-hidden', 'true');
    Object.assign(ring.style, { position: 'fixed', pointerEvents: 'none', zIndex: '2147483647',
      boxSizing: 'border-box', border: `${look.width}px solid ${look.ring}`, background: 'transparent',
      // A soft shadow keeps the ring readable on light pages.
      boxShadow: '0 0 0 1px rgba(0,0,0,0.35), 0 6px 24px rgba(0,0,0,0.45)',
      borderRadius: `${look.radius}px`, display: 'none', left: '0px', top: '0px', width: '0px', height: '0px' });
    ringShown = false;
    (document.body || document.documentElement).append(ring);
  }
  function cornerRadius(e) {
    let r = 0;
    try { r = parseFloat(getComputedStyle(e).borderTopLeftRadius); } catch { r = 0; }
    return Number.isFinite(r) ? r : 0;
  }
  function draw() {
    ensureRing();
    if (!navigationMode || !document.hasFocus() || !visible(current)) {
      if (ringShown) { ring.style.display = 'none'; ringShown = false; }
      return;
    }
    const r = current.getBoundingClientRect(), out = look.offset + look.width;
    // Keep the whole ring on screen for controls at the edges.
    const left = Math.max(2, r.x - out), top = Math.max(2, r.y - out);
    const width = Math.min(innerWidth - 2, r.right + out) - left, height = Math.min(innerHeight - 2, r.bottom + out) - top;
    const own = cornerRadius(current);
    const radius = Math.min(own > 0 ? own + out : look.radius, height / 2);
    const next = { left: `${Math.round(left)}px`, top: `${Math.round(top)}px`, width: `${Math.round(width)}px`,
      height: `${Math.round(height)}px`, borderRadius: `${Math.round(radius)}px` };
    if (!ringShown) {
      // Appear in place (fade in), then glide from there on.
      Object.assign(ring.style, { transition: 'none', opacity: '0', display: 'block' }, next);
      void ring.offsetWidth;
      const ease = 'cubic-bezier(0.33, 1, 0.68, 1)'; // OutCubic, as in the launcher
      ring.style.transition = ['left', 'top', 'width', 'height', 'border-radius', 'opacity']
        .map(p => `${p} ${look.ms}ms ${ease}`).join(', ');
      ring.style.opacity = '1';
      ringShown = true;
      return;
    }
    for (const [k, v] of Object.entries(next)) if (ring.style[k] !== v) ring.style[k] = v;
  }
  function focus(e) {
    current = e; navigationMode = true;
    if (!e) return;
    if (!e.hasAttribute('tabindex') && !e.matches('button,a,input,textarea,select')) e.tabIndex = -1;
    // Synchronize Flutter/browser focus as well as our outline. TV selection
    // remains authoritative if Flutter redirects focus to its editing host.
    if (e.tagName === 'FLT-SEMANTICS' && editing()) active().blur();
    e.focus({ preventScroll: true });
    draw();
    // Hover reveals player/tooltips, but never activates or consents.
    const r = e.getBoundingClientRect();
    e.dispatchEvent(new MouseEvent('mouseover', { bubbles: true, clientX: r.x + r.width / 2, clientY: r.y + r.height / 2 }));
  }
  function selected(list) {
    if (navigationMode && list.includes(current)) return current;
    const a = active();
    return list.find(e => e === a || inside(a, e)) || (list.includes(current) ? current : list[0]) || null;
  }
  function bridge(action) {
    if (action.type === 'click') ignorePointerUntil = performance.now() + 400;
    if (core.validAction(action) && typeof globalThis.__theatreTvInput === 'function')
      globalThis.__theatreTvInput(JSON.stringify(action));
  }
  function key(key) {
    nativeKeys.set(key, performance.now() + 600);
    bridge({ type: 'key', key });
  }
  function requestRecovery(explicit = false) {
    const now = performance.now();
    if (now < recoveryUntil || (!explicit && now < nextRecovery)) return false;
    recoveryUntil = now + 250; nextRecovery = now + 1000;
    current = null; navigationMode = false; keyboardPrimed = false; dirty = true;
    padArmed = false; repeat.step(null, now);
    enableSemantics();
    // The parent checks launcher ownership/overlay/idle before focusing or
    // sending a trusted Tab. Never activate anything as part of recovery.
    bridge({ type: 'refocus' });
    setTimeout(() => {
      dirty = true; enableSemantics();
      if (!document.hidden && document.hasFocus() && keyboardPrimed) {
        const list = targets(); if (list.length) focus(selected(list));
      }
    }, 250);
    return true;
  }
  function activate() {
    const list = targets(), e = selected(list);
    if (!e) { requestRecovery(); return; }
    focus(e);
    const r = e.getBoundingClientRect();
    // Real browser pointer events support Flutter/canvas and user-gesture APIs.
    bridge({ type: 'click', x: Math.max(1, Math.min(innerWidth - 1, r.x + r.width / 2)),
      y: Math.max(1, Math.min(innerHeight - 1, r.y + r.height / 2)) });
  }
  function scroll(direction, e) {
    const horizontal = ['left', 'right'].includes(direction), amount = (horizontal ? innerWidth : innerHeight) * 0.65;
    let scroller = parent(e);
    while (scroller && !(horizontal ? scroller.scrollWidth > scroller.clientWidth + 5 : scroller.scrollHeight > scroller.clientHeight + 5)) scroller = parent(scroller);
    const delta = amount * (['left', 'up'].includes(direction) ? -1 : 1);
    (scroller || window).scrollBy({ left: horizontal ? delta : 0, top: horizontal ? 0 : delta, behavior: 'instant' });
    dirty = true;
    setTimeout(() => { const list = targets(); if (list.length) focus(selected(list)); }, 80);
  }
  function move(direction, fromPad = false) {
    if (performance.now() < recoveryUntil) return;
    dirty = true; enableSemantics();
    if ((!keyboardPrimed || (current && !visible(current))) && requestRecovery()) return;
    const list = targets(); if (!list.length) { requestRecovery(); return; }
    const e = selected(list);
    if (!current || !list.includes(current)) { focus(e); return; }
    if (fromPad && (e.matches('input[type=range],[role=slider]')) && ['left', 'right'].includes(direction)) {
      key(direction === 'left' ? 'ArrowLeft' : 'ArrowRight'); return;
    }
    const candidates = list.filter(x => x !== e);
    const index = core.nextIndex(e.getBoundingClientRect(), candidates.map(x => x.getBoundingClientRect()), direction);
    if (index >= 0) focus(candidates[index]); else scroll(direction, e);
  }
  function back(fromPad = false) {
    if (fromPad && editing()) { active().blur(); current = null; return; }
    if (document.fullscreenElement) { key('Escape'); return; }
    const list = targets();
    const close = list.find(e => /^(back|go back|terug|vorige|close|sluiten)(\b|$)/i.test((e.getAttribute('aria-label') || e.getAttribute('title') || e.textContent || '').trim()));
    if (close) { focus(close); activate(); return; }
    const modal = elements().some(e => e.matches('[aria-modal=true],[role=dialog],[role=alertdialog],dialog[open],#onetrust-pc-sdk') && visible(e));
    if (modal) { key('Escape'); return; }
    if (history.length > 1) { history.back(); current = null; navigationMode = false; }
    else key('Escape'); // Root stays in the app. Guide/Home remains the host exit.
  }
  function onKey(e) {
    if (nativeKeys.get(e.key) > performance.now()) { nativeKeys.delete(e.key); return; }
    if (e.altKey || e.ctrlKey || e.metaKey) return;
    if (e.key === 'Tab') {
      if (e.isTrusted) keyboardPrimed = true;
      navigationMode = false; current = null; dirty = true; return;
    }
    const field = e.composedPath()[0];
    if (editing(field) && !(navigationMode && visible(current) && !editing(current))) {
      // Single-line forms still need Up/Down navigation; keep caret movement,
      // deletion, submission and multiline editing native.
      if (e.key === 'Escape') { e.preventDefault(); e.stopImmediatePropagation(); field.blur(); return; }
      if (!(field.tagName === 'INPUT' && !['number', 'date', 'time'].includes(field.type)
        && ['ArrowUp', 'ArrowDown'].includes(e.key))) return;
    }
    const direction = { ArrowLeft: 'left', ArrowRight: 'right', ArrowUp: 'up', ArrowDown: 'down' }[e.key];
    const a = active();
    if (direction && a?.matches('input[type=range],[role=slider],select') && ['ArrowLeft', 'ArrowRight'].includes(e.key)) return;
    if (direction || ['Enter', 'Escape', 'Backspace', 'BrowserBack'].includes(e.key)) {
      e.preventDefault(); e.stopImmediatePropagation();
      if (direction) move(direction); else if (!e.repeat) e.key === 'Enter' ? activate() : back();
    }
  }
  function enableSemantics() {
    for (const e of elements()) if (e.tagName === 'FLT-SEMANTICS-PLACEHOLDER') e.click();
    // This only enables Flutter's accessibility tree. It never accepts cookies,
    // logs in, changes playback rights or reads form values.
  }
  function frame(now) {
    if (!document.hidden) {
      if (now - lastPadTime > 30) {
        lastPadTime = now;
        let pads = [];
        try { pads = [...(navigator.getGamepads?.() || [])].filter(p => p?.connected); } catch { /* Permissions or hotplug must not stop keyboard navigation. */ }
        if (pads.some(p => p.buttons?.[16]?.pressed)) {
          padArmed = false; repeat.step(null, now); draw(); requestAnimationFrame(frame); return;
        }
        const action = pads.map(core.gamepadAction).find(Boolean) || null;
        if (paused) { paused = false; padArmed = false; repeat.step(null, now); }
        if (!action) padArmed = true;
        const fire = repeat.step(padArmed ? action : null, now);
        if (fire === 'refocus') requestRecovery(true);
        else if (fire && !document.hasFocus()) {
          if (['left', 'right', 'up', 'down'].includes(fire)) requestRecovery();
          // A/B cannot activate stale content while browser chrome owns focus.
        } else if (now >= recoveryUntil) {
          if (fire === 'activate') activate(); else if (fire === 'back') back(true); else if (fire) move(fire, true);
        }
      }
    } else { paused = true; padArmed = false; repeat.step(null, now); }
    draw(); requestAnimationFrame(frame);
  }
  addEventListener('keydown', onKey, true);
  addEventListener('pointerdown', () => {
    keyboardPrimed = false;
    if (performance.now() > ignorePointerUntil) { navigationMode = false; draw(); }
  }, true);
  addEventListener('pointermove', e => { if (e.isTrusted && performance.now() > ignorePointerUntil) { navigationMode = false; draw(); } }, true);
  addEventListener('blur', () => { paused = true; padArmed = false; keyboardPrimed = false; draw(); });
  setInterval(enableSemantics, 1500);
  // Timers freeze with bfcache; do not permanently remove semantics recovery
  // when Back restores this same document.
  addEventListener('pageshow', () => { keyboardPrimed = false; current = null; dirty = true; });
  globalThis.TheatreTVNavigation = { snapshot: () => ({ count: targets().length,
    selectedTag: current?.tagName || null, rect: current && visible(current) ? current.getBoundingClientRect().toJSON() : null,
    navigationMode, focused: document.hasFocus(), visibility: document.visibilityState,
    padArmed, keyboardPrimed, recovering: performance.now() < recoveryUntil,
    pollAge: performance.now() - lastPadTime }) };
  enableSemantics(); requestAnimationFrame(frame);
  if (typeof globalThis.__theatreTvInput === 'function') globalThis.__theatreTvInput('{"type":"ready"}');
})();
