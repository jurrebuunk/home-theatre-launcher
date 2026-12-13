'use strict';
const { spawn, execFile } = require('node:child_process');
const { promisify } = require('node:util');
const { readFileSync, mkdirSync, chmodSync } = require('node:fs');
const { join } = require('node:path');
const { EventEmitter } = require('node:events');
const { validAction, hostAllowsRefocus, theme } = require('./core.cjs');
const execFileAsync = promisify(execFile);

async function recoveryAllowed() {
  try {
    const { stdout } = await execFileAsync(process.env.HTL_WEB_BUSCTL || 'busctl', [
      '--user', '--json=short', 'call', 'nl.jurrebuunk.HomeTheatre', '/nl/jurrebuunk/HomeTheatre',
      'org.freedesktop.DBus.Properties', 'GetAll', 's', 'nl.jurrebuunk.HomeTheatre1',
    ], { timeout: 1000, maxBuffer: 16384 });
    return hostAllowsRefocus(JSON.parse(stdout), process.env.HTL_WEB_APP_ID);
  } catch { return false; } // Fail closed if the host/menu state is unavailable.
}
async function recoverPage(cdp, sessionId, allowed = recoveryAllowed) {
  if (!await allowed()) return false;
  await cdp.send('Page.bringToFront', {}, sessionId);
  await cdp.send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Tab', code: 'Tab', windowsVirtualKeyCode: 9 }, sessionId);
  await cdp.send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Tab', code: 'Tab', windowsVirtualKeyCode: 9 }, sessionId);
  return true;
}
async function repairUnfocusedPage(cdp, sessionId, allowed = recoveryAllowed) {
  const state = await cdp.send('Runtime.evaluate', {
    expression: 'document.visibilityState === "visible" && !document.hasFocus()', returnByValue: true,
  }, sessionId);
  return state.result?.value === true ? recoverPage(cdp, sessionId, allowed) : false;
}

class CdpPipe extends EventEmitter {
  constructor(input, output) {
    super(); this.input = input; this.buffer = ''; this.next = 1; this.pending = new Map();
    output.setEncoding('utf8');
    output.on('data', data => {
      this.buffer += data;
      let end;
      while ((end = this.buffer.indexOf('\0')) >= 0) {
        const packet = this.buffer.slice(0, end); this.buffer = this.buffer.slice(end + 1);
        if (!packet) continue;
        let message; try { message = JSON.parse(packet); } catch { continue; }
        const pending = this.pending.get(message.id);
        if (pending) {
          clearTimeout(pending.timer); this.pending.delete(message.id);
          message.error ? pending.reject(message.error) : pending.resolve(message.result);
        } else if (message.method) this.emit(message.method, message);
      }
    });
    input.on('error', () => {}); // Child exiting can close the pipe mid-command.
    output.on('close', () => {
      for (const p of this.pending.values()) { clearTimeout(p.timer); p.reject(new Error('Browser closed')); }
      this.pending.clear();
    });
  }
  send(method, params = {}, sessionId) {
    return new Promise((resolve, reject) => {
      const id = this.next++;
      const timer = setTimeout(() => { this.pending.delete(id); reject(new Error('Browser command timeout')); }, 5000);
      this.pending.set(id, { resolve, reject, timer });
      this.input.write(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }) + '\0');
    });
  }
}

async function run(argv) {
  const [executable, ...args] = argv;
  if (!executable || args.some(a => a.startsWith('--remote-debugging-port'))) {
    throw new Error('TV navigation requires its private browser pipe, never a debugging TCP port');
  }
  const chrome = spawn(executable, [...args, '--remote-debugging-pipe', '--force-renderer-accessibility'], {
    stdio: ['ignore', 'inherit', 'inherit', 'pipe', 'pipe'],
  });
  const cdp = new CdpPipe(chrome.stdio[3], chrome.stdio[4]);
  const source = `globalThis.TheatreTvNavTheme = ${JSON.stringify(theme(process.env.HTL_WEB_THEME))};\n`
    + readFileSync(join(__dirname, 'core.cjs'), 'utf8') + '\n' + readFileSync(join(__dirname, 'page.js'), 'utf8');
  const sessions = new Set(), lastAction = new Map(), lastRecovery = new Map(), recovering = new Set();
  let stopping = false;
  const stop = () => { if (!stopping) { stopping = true; chrome.kill('SIGTERM'); } };
  process.on('SIGTERM', stop); process.on('SIGINT', stop);
  chrome.on('error', () => { console.error('[tv-navigation] Could not start browser'); process.exitCode = 1; });
  chrome.on('exit', (code, signal) => { stopping = true; process.exit(signal && !['SIGTERM', 'SIGINT'].includes(signal) ? 1 : (code || 0)); });
  cdp.on('Target.attachedToTarget', async message => {
    const { sessionId, targetInfo } = message.params;
    try {
      if (targetInfo.type === 'page') {
        sessions.add(sessionId);
        await cdp.send('Page.enable', {}, sessionId);
        await cdp.send('Runtime.enable', {}, sessionId);
        await cdp.send('Runtime.addBinding', { name: '__theatreTvInput', executionContextName: 'TheatreTVNavigation' }, sessionId);
        await cdp.send('Page.addScriptToEvaluateOnNewDocument', { source, worldName: 'TheatreTVNavigation', runImmediately: true }, sessionId);
        console.info('[tv-navigation] Page navigation agent attached');
      }
    } catch { console.warn('[tv-navigation] Page changed during attachment; retry on next navigation'); }
    finally { cdp.send('Runtime.runIfWaitingForDebugger', {}, sessionId).catch(() => {}); }
  });
  cdp.on('Target.detachedFromTarget', message => {
    sessions.delete(message.params.sessionId); lastAction.delete(message.params.sessionId); lastRecovery.delete(message.params.sessionId);
  });
  async function recover(sessionId, checkFocus = false) {
    const now = Date.now();
    if (recovering.has(sessionId) || now - (lastRecovery.get(sessionId) || 0) < 750) return;
    recovering.add(sessionId);
    try {
      const repaired = checkFocus ? await repairUnfocusedPage(cdp, sessionId) : await recoverPage(cdp, sessionId);
      if (repaired) lastRecovery.set(sessionId, Date.now());
    } finally { recovering.delete(sessionId); }
  }
  // A browser-chrome focus loss can stop Chrome delivering gamepad data at
  // all. Recover that locally without requiring an input event. Never switch
  // between multiple auth windows, and never focus over the host menu/idle.
  let checkingFocus = false;
  setInterval(async () => {
    if (stopping || checkingFocus || sessions.size !== 1) return;
    checkingFocus = true;
    try { await recover(sessions.values().next().value, true); } catch { /* Navigation/closing target. */ }
    finally { checkingFocus = false; }
  }, 1000).unref();
  cdp.on('Runtime.bindingCalled', async message => {
    if (message.params.name !== '__theatreTvInput' || !sessions.has(message.sessionId)) return;
    let action; try { action = JSON.parse(message.params.payload); } catch { return; }
    if (action?.type === 'ready') { console.info('[tv-navigation] Page navigation agent ready'); return; }
    if (!validAction(action)) return;
    if (action.type === 'refocus') { try { await recover(message.sessionId); } catch { /* Page changed. */ } return; }
    const now = Date.now();
    if (now - (lastAction.get(message.sessionId) || 0) < 45) return;
    lastAction.set(message.sessionId, now);
    try {
      if (action.type === 'click') {
        await cdp.send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: action.x, y: action.y }, message.sessionId);
        await cdp.send('Input.dispatchMouseEvent', { type: 'mousePressed', x: action.x, y: action.y, button: 'left', buttons: 1, clickCount: 1 }, message.sessionId);
        await cdp.send('Input.dispatchMouseEvent', { type: 'mouseReleased', x: action.x, y: action.y, button: 'left', buttons: 0, clickCount: 1 }, message.sessionId);
      } else {
        const code = { Escape: 27, ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40 }[action.key];
        await cdp.send('Input.dispatchKeyEvent', { type: 'keyDown', key: action.key, code: action.key, windowsVirtualKeyCode: code }, message.sessionId);
        await cdp.send('Input.dispatchKeyEvent', { type: 'keyUp', key: action.key, code: action.key, windowsVirtualKeyCode: code }, message.sessionId);
      }
    } catch { /* A closing window/navigation invalidates its target; no data is logged. */ }
  });
  try {
    await cdp.send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true });
  } catch {
    console.error('[tv-navigation] Browser navigation initialization failed'); stop(); process.exitCode = 1;
  }
}
// The launcher's web app runner: everything comes from the app's environment
// (set by the NixOS module); extra arguments go to the browser.
//   HTL_WEB_APP_ID   app id: Wayland app_id, profile name, host focus checks
//   HTL_WEB_URL      page to open
//   HTL_WEB_BROWSER  Chromium-based browser executable
//   HTL_WEB_PROFILE  profile folder name under $XDG_DATA_HOME/home-theatre (default: app id)
function browserArgv(env, extra) {
  const id = env.HTL_WEB_APP_ID, url = env.HTL_WEB_URL, browser = env.HTL_WEB_BROWSER;
  if (!id || !url || !browser) throw new Error('HTL_WEB_APP_ID, HTL_WEB_URL and HTL_WEB_BROWSER are required');
  const profileName = env.HTL_WEB_PROFILE || id;
  if (!/^[A-Za-z0-9._-]+$/.test(profileName) || profileName.startsWith('.')) throw new Error('Invalid profile name');
  const data = env.XDG_DATA_HOME || join(env.HOME || '/', '.local', 'share');
  // Dedicated persistent profile per app: cookies and logins stay there and
  // never attach to an unrelated browser instance.
  const profile = join(data, 'home-theatre', profileName);
  mkdirSync(profile, { recursive: true, mode: 0o700 });
  chmodSync(profile, 0o700);
  return [browser, `--user-data-dir=${profile}`, `--class=${id}`, '--ozone-platform=wayland',
    '--no-first-run', '--no-default-browser-check', '--disable-session-crashed-bubble',
    '--autoplay-policy=no-user-gesture-required', '--kiosk', ...extra, url];
}
if (require.main === module) {
  process.umask(0o077);
  Promise.resolve()
    .then(() => run(process.env.HTL_WEB_URL ? browserArgv(process.env, process.argv.slice(2)) : process.argv.slice(2)))
    .catch(e => { console.error(`[tv-navigation] Invalid browser invocation: ${e.message}`); process.exitCode = 1; });
}
module.exports = { CdpPipe, recoverPage, repairUnfocusedPage, browserArgv };
