{ self }:
# A complete launcher to try out in a VM (`nix run .#vm`): a fake game
# streaming PC with box art (and an unpaired one to pair), a Wii-style game
# library whose "emulator" is a terminal — so the in-app menu's save / load
# key presses show up in it — and an Android TV stand-in with a system unit,
# so closing shows its steps. Nothing here talks to real hardware.
{ pkgs, lib, modulesPath, ... }:
let
  fakeSunshine = pkgs.writeText "fake-sunshine.py" (builtins.readFile ./tests/fake-sunshine.py);
  backgrounds = ../launcher/assets/backgrounds;

  # Box art as PNG, rendered from the launcher's demo artwork.
  art = pkgs.runCommand "htl-demo-art" { nativeBuildInputs = [ pkgs.librsvg ]; } ''
    mkdir -p $out/stream $out/wii
    i=1
    for n in desktop virtual-desktop steam-big-picture ember-coast night-circuit hollow-peaks tide-runner glass-orbit salt-signal; do
      rsvg-convert -w 600 -h 800 ${backgrounds}/boxart-$n.svg -o $out/stream/$i.png
      i=$((i + 1))
    done
    for n in "Harbor Kart" "Lantern Bowl" "Sky Garden" "Pebble Party" "Tin Knight" "Meadow Tennis"; do
      slug=$(echo "$n" | tr 'A-Z ' 'a-z-')
      rsvg-convert -w 600 -h 800 ${backgrounds}/boxart-$slug.svg -o "$out/wii/$n.png"
      echo "demo game" > "$out/wii/$n.rvz"
    done
  '';

  certs = pkgs.runCommand "htl-demo-certs" { nativeBuildInputs = [ pkgs.openssl ]; } ''
    mkdir $out
    for n in server client; do
      openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=$n" \
        -keyout $out/$n.key -out $out/$n.pem 2>/dev/null
    done
  '';
  # moonlight-qt's settings with the paired fake PC (QSettings INI format).
  moonlightConf = pkgs.runCommand "Moonlight.conf" { nativeBuildInputs = [ pkgs.python3 ]; } ''
    python3 - <<EOF
    def ba(path):
        return '"@ByteArray(' + open(path).read().replace("\n", "\\\\n") + ')"'
    open("$out", "w").write("\n".join([
        "[General]",
        "certificate=" + ba("${certs}/client.pem"),
        "key=" + ba("${certs}/client.key"),
        "",
        "[hosts]",
        "1\\\\hostname=Gaming PC",
        "1\\\\uuid=F00D-CAFE",
        "1\\\\localaddress=127.0.0.1",
        "1\\\\localport=47989",
        "1\\\\srvcert=" + ba("${certs}/server.pem"),
        "size=1",
        ""]))
    EOF
  '';

  # A window that shows what would run, like the real app would.
  stage = title: pkgs.writeShellScript "htl-demo-stage" ''
    printf '\n\n   \e[1m%s\e[0m\n\n   %s\n\n   Guide / Home / F1 opens the in-app menu.\n\n' "${title}" "$*"
    exec ${pkgs.coreutils}/bin/sleep infinity
  '';
  window = appId: title: [ "${pkgs.foot}/bin/foot" "--app-id=${appId}" "-o" "colors-dark.background=1b1818"
                           "-o" "main.font=IBM Plex Mono:size=18" "${stage title}" ];
  # Moonlight: a menu window first, then the stream window (as moonlight-qt).
  fakeMoonlight = pkgs.writeShellScript "moonlight" ''
    exec ${lib.escapeShellArgs (window "com.moonlight_stream.Moonlight" "Game streaming (demo)")} "$@"
  '';
  # The "emulator": save / load key presses typed by wtype appear in it.
  fakeEmulator = pkgs.writeShellScript "emulator" ''
    exec ${pkgs.foot}/bin/foot --app-id=htl-demo-wii -o colors-dark.background=1b1818 \
      -o "main.font=IBM Plex Mono:size=18" ${pkgs.bash}/bin/bash -c '
        printf "\n\n   \e[1mPlaying %s\e[0m\n\n   Save / load states from the in-app menu: the keys arrive here.\n\n" "$(basename "$1")"
        while IFS= read -rsn1 k; do printf "   key: %q\n" "$k"; done' _ "$@"
  '';
in
{
  imports = [ self.nixosModules.default ];

  networking.hostName = "home-theatre-demo";
  system.stateVersion = "26.05";
  environment.systemPackages = [ pkgs.foot ];
  fonts.packages = [ pkgs.ibm-plex ];

  # Log in on the serial console / ssh as root without a password (VM only).
  users.users.root.initialHashedPassword = "";
  services.getty.autologinUser = lib.mkDefault "root";

  systemd.services.htl-demo-container = {
    description = "Stand-in for Android's container service";
    serviceConfig = {
      ExecStart = "${pkgs.coreutils}/bin/sleep infinity";
      ExecStop = "${pkgs.coreutils}/bin/sleep 2"; # so the closing steps are visible
    };
  };
  systemd.services.htl-demo-gaming-pc = {
    description = "Fake game streaming PC";
    wantedBy = [ "multi-user.target" ];
    environment = {
      FAKE_APPS = "1:Desktop,2:Virtual Desktop,3:Steam Big Picture,4:Ember Coast,5:Night Circuit,6:Hollow Peaks,7:Tide Runner,8:Glass Orbit,9:Salt Signal";
      FAKE_ART = "${art}/stream";
    };
    serviceConfig.ExecStart = "${pkgs.python3}/bin/python3 ${fakeSunshine} 'Gaming PC' F00D-CAFE 47989 47984 "
      + "${certs}/server.pem ${certs}/server.key ${certs}/client.pem";
  };
  systemd.services.htl-demo-office-pc = {
    description = "Fake unpaired PC (shows up under Found on network)";
    wantedBy = [ "multi-user.target" ];
    serviceConfig.ExecStart = "${pkgs.python3}/bin/python3 ${fakeSunshine} 'Office PC' BEEF-0FF1CE 48989";
  };
  services.avahi = { enable = true; publish = { enable = true; userServices = true; }; };

  # moonlight-qt's settings with the paired fake PC, writable by the launcher.
  systemd.services.htl-demo-moonlight-conf = {
    description = "Install the demo Moonlight settings";
    wantedBy = [ "multi-user.target" ];
    before = [ "greetd.service" "display-manager.service" ];
    unitConfig.ConditionPathExists = "!/home/theatre/.config/Moonlight Game Streaming Project/Moonlight.conf";
    serviceConfig.Type = "oneshot";
    script = ''
      install -d -o theatre -g users -m 700 /home/theatre/.config "/home/theatre/.config/Moonlight Game Streaming Project"
      install -o theatre -g users -m 600 ${moonlightConf} "/home/theatre/.config/Moonlight Game Streaming Project/Moonlight.conf"
    '';
  };

  services.home-theatre-launcher = {
    enable = true;
    behavior.internet.interface = "eth0";
    behavior.moonlight.refreshSeconds = 3;
    behavior.idle.timeout = 120;
    behavior.idle.background = { type = "slideshow"; images = [ "builtin:lake" "builtin:dusk" ]; interval = 8; dim = 0.25; };
    apps = [
      ((self.lib.apps.moonlight { inherit pkgs; }) // {
        command = [ "${fakeMoonlight}" ];
        ready.window.appId = "com.moonlight_stream.Moonlight";
      })
      {
        id = "wii";
        label = "Nintendo Wii";
        icon = "builtin:wii";
        type = "library";
        command = [ "${fakeEmulator}" ];
        library = { directories = [ "${art}/wii" ]; extensions = [ "rvz" ]; arguments = [ "{file}" ]; };
        players = 4;
        playersLabel = "Wii Remotes";
        saveStates = {
          slots = 6;
          save = [ "${pkgs.wtype}/bin/wtype" "-M" "shift" "-k" "F{slot}" "-m" "shift" ];
          load = [ "${pkgs.wtype}/bin/wtype" "-k" "F{slot}" ];
        };
        ready.window.appId = "htl-demo-wii";
      }
      {
        id = "android-tv";
        label = "Android TV";
        icon = "builtin:android-tv";
        command = window "htl-demo-android" "Android TV (demo)";
        systemUnits = [ "htl-demo-container.service" ];
        ready.window.appId = "htl-demo-android";
      }
      # Real web apps in the web runner (Chromium: no DRM video, so Ziggo's
      # streams do not play here, but its pages and the navigation do).
      {
        id = "ziggo-go";
        label = "Ziggo GO";
        type = "web";
        web.url = "https://www.ziggogo.tv/";
      }
      {
        id = "npo-start";
        label = "NPO Start";
        type = "web";
        web.url = "https://npo.nl/start";
      }
    ];
  };

  virtualisation.vmVariant = {
    virtualisation = {
      memorySize = 4096;
      cores = 4;
      resolution = { x = 1920; y = 1080; };
      # Software rendering in the guest, so it runs on any host (QEMU from
      # this flake cannot load the host's OpenGL driver). Blur and rounded
      # box art need the GPU renderer, so here they are off / square.
      qemu.options = [ "-vga none" "-device virtio-vga,xres=1920,yres=1080" "-display gtk,zoom-to-fit=on" ];
    };
    services.home-theatre-launcher.behavior.compositor.renderer = "pixman";
  };
}
