{ self }:
# Boots the demo VM (`nix run .#vm`) and walks through it: home, the Wii
# library, a game with the in-app menu and a save state, a stream with its
# menu, and Android TV closing with its steps. Screenshots of each step.
{
  name = "home-theatre-launcher-demo";

  nodes.machine = { lib, ... }: {
    imports = [ (import ../demo.nix { inherit self; }) ];
    virtualisation.memorySize = 3072;
    virtualisation.resolution = { x = 1920; y = 1080; };
    virtualisation.qemu.options = [ "-vga none" "-device virtio-gpu-pci,xres=1920,yres=1080" ];
    services.home-theatre-launcher.behavior.compositor.renderer = "pixman";
    services.getty.autologinUser = lib.mkForce null;
  };

  testScript = ''
    import json
    import time

    def user(cmd):
        return machine.succeed(
            "runuser -u theatre -- env XDG_RUNTIME_DIR=/run/user/1000 "
            "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus " + cmd)

    def call(method, *args):
        return user("busctl --user --json=short call nl.jurrebuunk.HomeTheatre /nl/jurrebuunk/HomeTheatre "
                    f"nl.jurrebuunk.HomeTheatre1 {method} " + " ".join(args))

    def value(method, *args):
        return json.loads(call(method, *args))["data"][0]

    def state():
        out = user("busctl --user get-property nl.jurrebuunk.HomeTheatre /nl/jurrebuunk/HomeTheatre "
                   "nl.jurrebuunk.HomeTheatre1 State")
        return out.split('"')[1]

    def wait(pred, what, timeout=60):
        deadline = time.time() + timeout
        last = None
        while time.time() < deadline:
            try:
                last = pred()
                if last:
                    return last
            except Exception as e:
                last = e
            time.sleep(0.5)
        raise Exception(f"timed out waiting for {what} (last: {last!r})")

    def key(k, pause=0.6):
        machine.send_key(k)
        time.sleep(pause)

    machine.wait_for_unit("multi-user.target")
    machine.wait_for_unit("htl-demo-gaming-pc.service")
    machine.wait_until_succeeds("pgrep -u theatre -f home-theatre-launcher", timeout=120)
    wait(lambda: state() == "launcher", "launcher", 120)
    time.sleep(3)
    machine.screenshot("01-home")

    with subtest("game streaming library from the fake PC, with box art"):
        call("OpenMoonlight")
        wait(lambda: any(h.startswith("F00D-CAFE online") for h in value("MoonlightHosts")), "host online")
        wait(lambda: len(value("MoonlightApps")) == 9, "nine games")
        machine.wait_until_succeeds("test -s /home/theatre/.cache/home-theatre-launcher/boxart/F00D-CAFE/4.png", timeout=30)
        time.sleep(2)
        machine.screenshot("02-streaming-library")
        key("esc")

    with subtest("Wii library, play a game, save a state from the in-app menu"):
        key("right")
        machine.screenshot("03-home-wii")
        key("ret", 2)                     # no game played yet: opens the library
        machine.screenshot("04-wii-library")
        key("ret")                        # Harbor Kart
        wait(lambda: state() == "running", "game running", 60)
        time.sleep(2)
        call("ToggleOverlay")
        time.sleep(2)
        machine.screenshot("05-wii-overlay")
        key("down"); key("down"); key("right")   # Close app → Wii Remotes → Save state
        key("ret", 1.5)
        machine.screenshot("06-save-states")
        key("ret", 2)                     # save to slot 1
        machine.wait_until_succeeds(
            "grep -q 'Harbor Kart.rvz' /home/theatre/.local/state/home-theatre-launcher/prefs.json", timeout=10)
        machine.screenshot("07-saved")
        call("Home")
        wait(lambda: state() == "launcher", "back home", 60)
        time.sleep(2)
        machine.screenshot("08-home-continue")
        recent = json.loads(machine.succeed("cat /home/theatre/.local/state/home-theatre-launcher/prefs.json"))
        assert recent["recent"]["wii"]["title"] == "Harbor Kart", recent

    with subtest("stream with the in-app menu"):
        assert value("MoonlightStream", "ss", "'Gaming PC'", "'Ember Coast'") == ""
        wait(lambda: state() == "running", "stream running", 60)
        time.sleep(2)
        call("ToggleOverlay")
        time.sleep(2)
        machine.screenshot("09-stream-overlay")
        call("Home")
        wait(lambda: state() == "launcher", "back home", 60)

    with subtest("Android TV closes with its steps"):
        call("Launch", "s", "android-tv")
        wait(lambda: state() == "running", "android running", 60)
        machine.succeed("systemctl is-active htl-demo-container.service")
        call("Home")
        wait(lambda: state() == "closing", "closing", 10)
        time.sleep(0.8)
        machine.screenshot("10-closing")
        wait(lambda: state() == "launcher", "closed", 60)
        machine.fail("systemctl is-active htl-demo-container.service")
        time.sleep(2)
        machine.screenshot("11-home-after")
  '';
}
