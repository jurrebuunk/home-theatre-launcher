"""AirPlay for the home theatre launcher.

htl-airplay receiver -- <uxplay argv...>
    Runs UxPlay (patched to print one "@htl <event>" line per event) and keeps
    $XDG_RUNTIME_DIR/htl-airplay/state.json up to date for the launcher:
    {state: idle | pin | playing, mode: audio | mirror | video, device, pin,
    progress}. SIGUSR1 drops the device: UxPlay restarts.

htl-airplay session
    The launcher's "airplay" app (htl-app-airplay.service). It lives while a
    device plays, shows it to the launcher over MPRIS (title, artist, cover
    art, position; play/pause and skip go back to the device over DACP) and
    drops the device when it is stopped (Close in the launcher).

htl-airplay disconnect
    Drop the device now (the launcher's "Not now" / Cancel).
"""

import asyncio
import json
import os
import shutil
import signal
import subprocess
import sys
import time
import urllib.request

RUNTIME = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "htl-airplay")
STATE = os.path.join(RUNTIME, "state.json")
COVER = os.path.join(RUNTIME, "cover.jpg")
METADATA = os.path.join(RUNTIME, "metadata")
DACP = os.path.join(RUNTIME, "dacp")
SYSTEMCTL = os.environ.get("HTL_SYSTEMCTL", "systemctl")
AVAHI_BROWSE = os.environ.get("HTL_AVAHI_BROWSE", "avahi-browse")
RECEIVER_UNIT = "htl-airplay.service"
SAMPLE_RATE = 44100
# The phone closes and reopens its connections when it switches between
# music and mirroring: only this long without one counts as gone.
IDLE_AFTER = 2.5
# The phone hangs up while its owner types the PIN and calls again with it:
# the code stays on screen this long (or until it plays, or Cancel).
PIN_SHOWN = 60


def log(*args):
    print("htl-airplay:", *args, file=sys.stderr, flush=True)


def write_state(state):
    os.makedirs(RUNTIME, exist_ok=True)
    tmp = STATE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f)
    os.replace(tmp, STATE)


def read_state():
    try:
        with open(STATE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {"state": "idle"}


def disconnect():
    subprocess.run([SYSTEMCTL, "--user", "kill", "--kill-whom=main", "-s", "SIGUSR1", RECEIVER_UNIT],
                   check=False)


# ---------------------------------------------------------------- receiver

class Receiver:
    def __init__(self, argv):
        self.argv = argv + ["-ca", COVER, "-md", METADATA, "-dacp", DACP]
        self.proc = None
        self.stopping = False
        self.idle_timer = None
        self.reset()

    def reset(self):
        self.state = {"state": "idle", "mode": "", "device": "", "model": "", "pin": "",
                      "progress": None, "since": 0}
        self.conns = 0
        self.pin_at = 0

    def publish(self):
        write_state(self.state)

    def set(self, **kv):
        changed = any(self.state.get(k) != v for k, v in kv.items())
        self.state.update(kv)
        if changed:
            log("state", {k: self.state[k] for k in ("state", "mode", "device", "pin")})
        self.publish()

    def go_idle(self, force=False):
        self.idle_timer = None
        if not force and self.state["state"] == "pin":
            left = self.pin_at + PIN_SHOWN - time.time()
            if left > 0:
                self.idle_timer = asyncio.get_running_loop().call_later(left, self.go_idle)
                return
        if self.conns == 0 and self.state["state"] != "idle":
            self.reset()
            self.publish()
            log("idle")
            for f in (COVER, METADATA):
                try:
                    os.remove(f)
                except OSError:
                    pass

    def playing(self, mode):
        # Mirroring wins over its own sound; music over nothing.
        if self.state["state"] == "playing" and self.state["mode"] in ("mirror", "video") and mode == "audio":
            return
        since = self.state["since"] if self.state["state"] == "playing" else time.time()
        self.set(state="playing", mode=mode, pin="", since=since)

    def event(self, line):
        parts = line.split(" ", 1)
        kind, rest = parts[0], parts[1] if len(parts) > 1 else ""
        loop = asyncio.get_running_loop()
        if kind == "request":
            model, _, name = rest.partition("\t")
            self.set(device=name or model, model=model)
        elif kind == "pin":
            self.pin_at = time.time()
            self.set(state="pin", pin=rest.strip())
        elif kind == "conns":
            self.conns = max(0, int(rest or 0))
            if self.conns > 0 and self.idle_timer:
                self.idle_timer.cancel()
                self.idle_timer = None
            elif self.conns == 0 and not self.idle_timer:
                self.idle_timer = loop.call_later(IDLE_AFTER, self.go_idle)
        elif kind == "audio":
            using_screen = rest.split()[:1] == ["1"]
            self.playing("mirror" if using_screen else "audio")
        elif kind == "mirror":
            self.playing("mirror")
        elif kind == "video":
            self.playing("video")
        elif kind == "progress":
            try:
                start, curr, end = (int(x) for x in rest.split())
            except ValueError:
                return
            self.set(progress={"start": start, "curr": curr, "end": end, "at": time.time()})
        elif kind == "reset":
            self.conns = 0
            self.go_idle(force=True)

    async def run_once(self):
        log("starting", " ".join(self.argv))
        self.proc = await asyncio.create_subprocess_exec(
            *self.argv, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
        buf = b""
        while True:
            chunk = await self.proc.stdout.read(4096)
            if not chunk:
                break
            buf += chunk
            # Progress lines end in \r without a newline.
            while True:
                cut = min((i for i in (buf.find(b"\n"), buf.find(b"\r")) if i >= 0), default=-1)
                if cut < 0:
                    break
                raw, buf = buf[:cut], buf[cut + 1:]
                line = raw.decode("utf-8", "replace").strip()
                if line.startswith("@htl "):
                    self.event(line[5:])
                elif "[destroyed object]" in line or "Error reading events from display" in line:
                    # Its Wayland connection is gone: no picture until it restarts.
                    print(line, flush=True)
                    log("display connection lost: restarting UxPlay")
                    self.drop()
                elif line and not line.startswith("audio progress"):
                    print(line, flush=True)
        code = await self.proc.wait()
        self.proc = None
        return code

    def drop(self):
        log("dropping the device")
        if self.proc and self.proc.returncode is None:
            self.proc.terminate()

    async def main(self):
        loop = asyncio.get_running_loop()
        loop.add_signal_handler(signal.SIGUSR1, self.drop)

        def stop():
            self.stopping = True
            if self.proc and self.proc.returncode is None:
                self.proc.terminate()
        loop.add_signal_handler(signal.SIGTERM, stop)
        loop.add_signal_handler(signal.SIGINT, stop)
        self.publish()
        while not self.stopping:
            code = await self.run_once()
            self.conns = 0
            if self.idle_timer:
                self.idle_timer.cancel()
            self.go_idle(force=True)
            if self.stopping:
                break
            log("uxplay exited with", code, "- restarting")
            await asyncio.sleep(1)
        self.reset()
        self.publish()


# ---------------------------------------------------------------- session (MPRIS)

def parse_metadata(text):
    out = {}
    for line in text.replace("\0", "").splitlines():
        key, sep, value = line.partition(": ")
        if sep and key in ("Title", "Artist", "Album") and value.strip():
            out[key.lower()] = value.strip()
    return out


def dacp_target(dacp_id):
    """Address of the device's remote-control service (iTunes_Ctrl_<id>)."""
    try:
        out = subprocess.run([AVAHI_BROWSE, "-rpt", "_dacp._tcp"], capture_output=True, text=True,
                             timeout=5).stdout
    except (OSError, subprocess.TimeoutExpired):
        return None
    for line in out.splitlines():
        f = line.split(";")
        if len(f) >= 9 and f[0] == "=" and f[3] == "iTunes_Ctrl_" + dacp_id:
            host = f[7]
            if ":" in host:
                if host.startswith("fe80"):
                    host = host + "%25" + f[1]
                host = "[" + host + "]"
            return host, f[8]
    return None


def dacp_send(command):
    try:
        with open(DACP) as f:
            dacp_id, active_remote = (f.read().split() + ["", ""])[:2]
    except OSError:
        log("no DACP remote key: the device did not send one")
        return
    target = dacp_target(dacp_id)
    if not target:
        log("DACP service of", dacp_id, "not found")
        return
    url = "http://%s:%s/ctrl-int/1/%s" % (target[0], target[1], command)
    try:
        req = urllib.request.Request(url, headers={"Active-Remote": active_remote})
        urllib.request.urlopen(req, timeout=3).read()
        log("DACP", command, "sent")
    except OSError as e:
        log("DACP", command, "failed:", e)


async def session():
    from dbus_next import Variant
    from dbus_next.aio import MessageBus
    from dbus_next.service import ServiceInterface, dbus_property, method, PropertyAccess

    loop = asyncio.get_running_loop()
    st = {"meta": {}, "art": "", "status": "Playing", "state": read_state()}

    def position_us():
        p = st["state"].get("progress")
        if not p:
            return 0
        sec = (p["curr"] - p["start"]) / SAMPLE_RATE
        if st["status"] == "Playing":
            sec += time.time() - p["at"]
        return int(max(0, sec) * 1e6)

    def mpris_metadata():
        s = st["state"]
        mode = s.get("mode", "")
        device = s.get("device") or "iPhone"
        m = {"mpris:trackid": Variant("o", "/nl/jurrebuunk/HomeTheatre/AirPlay/track")}
        if mode == "audio":
            meta = st["meta"]
            m["xesam:title"] = Variant("s", meta.get("title", device))
            if meta.get("artist"):
                m["xesam:artist"] = Variant("as", [meta["artist"]])
            if meta.get("album"):
                m["xesam:album"] = Variant("s", meta["album"])
            if st["art"]:
                m["mpris:artUrl"] = Variant("s", "file://" + st["art"])
            p = s.get("progress")
            if p and p["end"] > p["start"]:
                m["mpris:length"] = Variant("x", int((p["end"] - p["start"]) / SAMPLE_RATE * 1e6))
        else:
            m["xesam:title"] = Variant("s", "Mirroring" if mode == "mirror" else "Video")
            m["xesam:artist"] = Variant("as", [device])
        return m

    class Root(ServiceInterface):
        def __init__(self):
            super().__init__("org.mpris.MediaPlayer2")

        @method()
        def Raise(self):
            pass

        @method()
        def Quit(self):
            disconnect()

        @dbus_property(access=PropertyAccess.READ)
        def CanQuit(self) -> "b":
            return True

        @dbus_property(access=PropertyAccess.READ)
        def CanRaise(self) -> "b":
            return False

        @dbus_property(access=PropertyAccess.READ)
        def HasTrackList(self) -> "b":
            return False

        @dbus_property(access=PropertyAccess.READ)
        def Identity(self) -> "s":
            return "AirPlay"

        @dbus_property(access=PropertyAccess.READ)
        def DesktopEntry(self) -> "s":
            return "home-theatre-airplay"

        @dbus_property(access=PropertyAccess.READ)
        def SupportedUriSchemes(self) -> "as":
            return []

        @dbus_property(access=PropertyAccess.READ)
        def SupportedMimeTypes(self) -> "as":
            return []

    class Player(ServiceInterface):
        def __init__(self):
            super().__init__("org.mpris.MediaPlayer2.Player")

        def remote(self, command):
            loop.run_in_executor(None, dacp_send, command)

        @method()
        def PlayPause(self):
            self.remote("playpause")
            st["status"] = "Paused" if st["status"] == "Playing" else "Playing"
            self.emit_properties_changed({"PlaybackStatus": st["status"]})

        @method()
        def Play(self):
            if st["status"] != "Playing":
                self.PlayPause()

        @method()
        def Pause(self):
            if st["status"] == "Playing":
                self.PlayPause()

        @method()
        def Stop(self):
            self.Pause()

        @method()
        def Next(self):
            self.remote("nextitem")

        @method()
        def Previous(self):
            self.remote("previtem")

        @method()
        def Seek(self, offset: "x"):
            pass

        @method()
        def SetPosition(self, track: "o", position: "x"):
            pass

        @dbus_property(access=PropertyAccess.READ)
        def PlaybackStatus(self) -> "s":
            return st["status"]

        @dbus_property(access=PropertyAccess.READ)
        def Metadata(self) -> "a{sv}":
            return mpris_metadata()

        @dbus_property(access=PropertyAccess.READ)
        def Position(self) -> "x":
            return position_us()

        @dbus_property(access=PropertyAccess.READ)
        def Rate(self) -> "d":
            return 1.0

        @dbus_property(access=PropertyAccess.READ)
        def MinimumRate(self) -> "d":
            return 1.0

        @dbus_property(access=PropertyAccess.READ)
        def MaximumRate(self) -> "d":
            return 1.0

        @dbus_property(access=PropertyAccess.READ)
        def Volume(self) -> "d":
            return 1.0

        @dbus_property(access=PropertyAccess.READ)
        def CanGoNext(self) -> "b":
            return st["state"].get("mode") == "audio"

        @dbus_property(access=PropertyAccess.READ)
        def CanGoPrevious(self) -> "b":
            return st["state"].get("mode") == "audio"

        @dbus_property(access=PropertyAccess.READ)
        def CanPlay(self) -> "b":
            return True

        @dbus_property(access=PropertyAccess.READ)
        def CanPause(self) -> "b":
            return True

        @dbus_property(access=PropertyAccess.READ)
        def CanSeek(self) -> "b":
            return False

        @dbus_property(access=PropertyAccess.READ)
        def CanControl(self) -> "b":
            return True

    bus = await MessageBus().connect()
    player = Player()
    bus.export("/org/mpris/MediaPlayer2", Root())
    bus.export("/org/mpris/MediaPlayer2", player)

    done = asyncio.Event()

    def stop():
        # Close in the launcher: the device goes too.
        log("stopped: dropping the device")
        disconnect()
        done.set()
    loop.add_signal_handler(signal.SIGTERM, stop)
    loop.add_signal_handler(signal.SIGINT, stop)

    # Watch the receiver's files; the first state may still be a PIN.
    mtimes = {}

    def changed(path):
        try:
            m = os.stat(path).st_mtime_ns
        except OSError:
            m = None
        if mtimes.get(path) != m:
            mtimes[path] = m
            return True
        return False

    def refresh():
        updates = {}
        if changed(STATE):
            old = st["state"]
            st["state"] = read_state()
            if st["state"].get("progress") != old.get("progress") and st["status"] != "Playing":
                st["status"] = "Playing"  # a new track or a seek: it plays
                updates["PlaybackStatus"] = st["status"]
            updates["Metadata"] = mpris_metadata()
        if changed(METADATA):
            try:
                with open(METADATA, encoding="utf-8", errors="replace") as f:
                    st["meta"] = parse_metadata(f.read())
            except OSError:
                st["meta"] = {}
            updates["Metadata"] = mpris_metadata()
        if changed(COVER):
            # A new file name per picture, so viewers do not keep the old one.
            art = ""
            try:
                if os.path.getsize(COVER) > 1024:
                    art = os.path.join(RUNTIME, "art-%d.jpg" % time.time_ns())
                    shutil.copyfile(COVER, art)
            except OSError:
                art = ""
            if st["art"]:
                try:
                    os.remove(st["art"])
                except OSError:
                    pass
            st["art"] = art
            updates["Metadata"] = mpris_metadata()
        if updates:
            player.emit_properties_changed(updates)

    refresh()
    await bus.request_name("org.mpris.MediaPlayer2.airplay")
    log("session started:", st["state"].get("mode"), st["state"].get("device"))
    started = time.time()
    idle_since = None
    while not done.is_set():
        refresh()
        if st["state"].get("state") == "idle":
            idle_since = idle_since or time.time()
            # Ended (or never began): back home.
            if time.time() - idle_since > 1.0 or (time.time() - started > 10):
                log("device gone: session ends")
                break
        else:
            idle_since = None
        try:
            await asyncio.wait_for(done.wait(), 0.5)
        except asyncio.TimeoutError:
            pass
    if st["art"]:
        try:
            os.remove(st["art"])
        except OSError:
            pass
    bus.disconnect()


def main():
    if len(sys.argv) >= 2 and sys.argv[1] == "receiver":
        argv = sys.argv[2:]
        if argv[:1] == ["--"]:
            argv = argv[1:]
        if not argv:
            sys.exit("usage: htl-airplay receiver -- uxplay [options]")
        os.makedirs(RUNTIME, exist_ok=True)
        asyncio.run(Receiver(argv).main())
    elif len(sys.argv) >= 2 and sys.argv[1] == "session":
        asyncio.run(session())
    elif len(sys.argv) >= 2 and sys.argv[1] == "disconnect":
        disconnect()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
