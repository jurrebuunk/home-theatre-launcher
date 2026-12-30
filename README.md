# Home Theatre Launcher

A minimal, controller-friendly TV launcher for NixOS. It is configured
entirely through Nix: one persistent **labwc** compositor, a fullscreen
**Qt 6 / QML** interface, and **systemd** supervising every app. You can
launch any application you configure; Moonlight, Dolphin and Waydroid are
ready-made examples.

The look is **Flatwork TV**: the picture is the interface. The focused app's
or game's artwork fills the screen, darkened and softly blurred, its name is
big on the picture and A does what the pill under it says (open the
**Library**, or **Open** an app); **Continue** with the last game sits next to
it, one step up and right. Focus lifts and rings; everything else steps
back. Pills for actions, rounded cards for content, sheets for menus; one flat
dim layer, no gradients or glass.

What is in it:

- **Home**: one row of app tiles, the backdrop following focus; A opens a
  library, Continue (up, right) resumes its last game.
- **Game streaming** (Moonlight): the games of your paired PCs as box art,
  Wake-on-LAN, host discovery and pairing; the in-app menu knows it is a
  stream (Suspend, Close on the host, switch to another game of the
  PC, stream resolution / frame rate / bitrate / statistics and Reconnect).
- **Game libraries** (e.g. Dolphin for the Wii): game files as box art, player
  slots with lights and battery, and **save states** from the in-app menu.
- **In-app menu** over a running app: session actions and a grid of quick
  settings (controllers, sound, network, Bluetooth, …), each opening its sheet.
- **Suspend**, like a console: Home leaves an app running behind home (still
  playing, muted or frozen, per app), its card says so, A resumes it and X
  closes it from home. One game at a time where apps say so.
- **Sleep** from anywhere (the remote's power button), with what plays
  (MPRIS: Spotify, a browser, …) and a fanart.tv background on the sleep screen.
- **Controllers**: players in order with battery, Swap A / B, controller as
  mouse for streams.
- Bluetooth, Network (Ethernet details, Wi-Fi with an on-screen keyboard),
  Sound (volume and output), notifications and a volume indicator over
  everything, readable start / stop errors, and an idle screen with a big
  clock over a slideshow.

![Home](docs/screenshots/home.png)
*Home: the last game's art fills the screen; A opens the library, Continue resumes.*

![In-app menu](docs/screenshots/overlay.png)
*In-app menu over a stream: session actions and quick settings.*

Try all of it in a VM with fake apps and a fake streaming PC: `nix run .#vm`
(see [Try it in a VM](#try-it-in-a-vm)).

## More screenshots

Rendered by the app itself (`--screenshot`, demo data) at 1920×1080. The
design is the *Flatwork TV* page of the Home Theatre Launcher design canvas;
`docs/design/` holds the earlier square design.

| | |
|---|---|
| ![Game streaming library](docs/screenshots/moonlight.png) | ![Wii library](docs/screenshots/library.png) |
| **Game streaming**: the PC's games as box art; *Running* marks what runs on the PC | **Game library** (Dolphin): the focused game fills the screen |
| ![Hosts](docs/screenshots/moonlight-hosts.png) | ![Host asleep](docs/screenshots/moonlight-asleep.png) |
| **Hosts**: wake, make main, remove; pair found PCs or add one by address | A sleeping host: Wake or choose another |
| ![Pair host](docs/screenshots/moonlight-pair.png) | ![Wii menu](docs/screenshots/overlay-wii.png) |
| **Pairing**: enter the PIN on the PC | In-app menu of a Wii game: Wii Remotes, save and load states |
| ![Save states](docs/screenshots/overlay-saves.png) | ![Wii Remotes](docs/screenshots/overlay-players.png) |
| **Save states**: six slots with when they were saved | **Wii Remotes**: four players, lights and battery |
| ![Controllers](docs/screenshots/overlay-controllers.png) | ![Stream settings](docs/screenshots/overlay-stream-settings.png) |
| **Controllers**: players, battery, Swap A / B, controller as mouse | **Stream**: resolution, frame rate, bitrate, statistics, Reconnect |
| ![Host menu](docs/screenshots/overlay-stream-host.png) | ![Stop playing](docs/screenshots/overlay-close.png) |
| **Host**: switch to another game of the PC | Stop playing / close confirmation |
| ![Starting](docs/screenshots/starting.png) | ![Closing](docs/screenshots/closing.png) |
| **Starting…** on the game's art; B cancels | **Closing…** with each part as it stops |
| ![Start failed](docs/screenshots/error-start.png) | ![Still closing](docs/screenshots/error-stop.png) |
| Start error with Retry / Dismiss and folded details | Cleanup incomplete: Stop again; other apps stay paused |
| ![Bluetooth](docs/screenshots/bluetooth.png) | ![Pairing](docs/screenshots/pairing.png) |
| **Bluetooth**: paired and nearby devices | **Pairing**: confirm the passkey; trust is opt-in |
| ![No adapter](docs/screenshots/bt-no-adapter.png) | ![Sound](docs/screenshots/sound.png) |
| No Bluetooth adapter | **Sound**: volume and output |
| ![Wi-Fi](docs/screenshots/network-wifi.png) | ![Wi-Fi password](docs/screenshots/network-password.png) |
| **Network → Wi-Fi** | Password with the on-screen keyboard (A type, X delete, Menu connect) |
| ![Ethernet](docs/screenshots/network-ethernet.png) | ![Idle](docs/screenshots/idle-image.png) |
| **Network → Ethernet**: link, internet, Automatic / Manual | **Idle screen**: big clock over a picture or slideshow |
| ![Notifications](docs/screenshots/notifications.png) | ![In-app Bluetooth](docs/screenshots/overlay-bluetooth.png) |
| **Notifications** (top right) and the volume indicator, never dimmed | Menus open as sheets over the running app |

## Use it from a NixOS flake

```nix
# flake.nix of the machine
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    home-theatre-launcher.url = "github:jurrebuunk/home-theatre-launcher";
    home-theatre-launcher.inputs.nixpkgs.follows = "nixpkgs";
  };
  outputs = { nixpkgs, home-theatre-launcher, ... }: {
    nixosConfigurations.tv = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit home-theatre-launcher; };
      modules = [ home-theatre-launcher.nixosModules.default ./configuration.nix ];
    };
  };
}
```

```nix
# configuration.nix
{ pkgs, home-theatre-launcher, ... }:
{
  services.home-theatre-launcher = {
    enable = true;
    user = "theatre";
    apps = [
      (home-theatre-launcher.lib.apps.moonlight { inherit pkgs; })
      (home-theatre-launcher.lib.apps.dolphin { inherit pkgs; directories = [ "/home/theatre/Games/Wii" ]; })
      (home-theatre-launcher.lib.apps.waydroid { inherit pkgs; })
      # any other application:
      {
        id = "kodi";
        label = "Kodi";
        icon = "material:live_tv";       # any Material Symbol, builtin:<name>, or a path
        backdrop = ./kodi-backdrop.jpg;   # fills the screen while the tile has focus
        command = [ "${pkgs.kodi-wayland}/bin/kodi" ];
        ready.window.appId = "kodi";
      }
    ];
    appearance = {
      uiScale = 1.25;                     # bigger for a far couch
      colors.accent = "#8aa1a8";
      focus = { scale = 1.08; ring = 4; dimRest = 0.55; };
      backdrop = { follow = "focus"; scrim = 0.5; };
      radius = { card = 20; sheet = 28; };
    };
    behavior.internet = {
      interface = "ens18";
      url = "https://example.net/generate_204";
      expectStatus = 204;
    };
    behavior.idle = {
      timeout = 600;                      # seconds without input
      background = {
        type = "slideshow";               # color | image | slideshow | video
        directory = "/srv/photos";        # re-read every time the idle screen starts
        interval = 30;
        fadeMs = 1500;
      };
    };
    behavior.network.networkmanager = true; # editable Wi-Fi / Ethernet (see below)
  };
  virtualisation.waydroid.enable = true;  # only needed for the waydroid preset
}
```

To add apps or change the layout or style, edit the Nix config and rebuild.
You never need to change the application source. The module turns the
options into a versioned, read-only JSON file
(`/etc/home-theatre-launcher/config.json`). The app checks that file again
at build time (`--check-config`), so an invalid setup fails the build
instead of failing on the TV.

### What the module sets up

- The `user` account (no password; groups `input`, `video`, `render`, `audio`).
- greetd autologin into a single persistent labwc, which restarts if it
  crashes. labwc runs with no keybindings, no menus and no window
  decorations. Set `session.enable = false` to use your own session.
- The `home-theatre-launcher` systemd user service (`Restart=always`).
- A polkit rule that lets the user start and stop **only** the system units
  that apps declare in `systemUnits`. No sudo.
- BlueZ, PipeWire with WirePlumber (Bluetooth audio), fonts, and graphics.

### Idle screen

After `behavior.idle.timeout` seconds without input on the launcher (never
while an app runs), a large clock and date appear over the background. Any
button, key or mouse movement wakes it; that first press is swallowed so it
never also launches something.

| `behavior.idle.background.type` | uses |
|---|---|
| `color` (default) | `color` (default: the page background) |
| `image` | `image`: a path, or `builtin:lake` or `builtin:dusk` (bundled photos; home and idle use them when nothing is set) |
| `slideshow` | `images` and/or `directory`, `interval`, `fadeMs` (cross-fade), `shuffle` |
| `video` | `video` (path or URL, looped), `muted` |

`fill` (`cover` / `contain`), `dim` (0–1, darkens pictures behind the
clock) and `blur` (0–64, 0 = sharp) apply to pictures and video. Set
`behavior.idle.enable = false` to turn it off. The date line uses
`behavior.clock.dateFormat` and `locale`.

### Appearance

Every token of the design is an option under `appearance` (sizes are px at
1920×1080, multiplied by `uiScale`):

| Option | Default | |
|---|---|---|
| `colors.{bg,sheet,card,raised,line,heading,text,muted,faint,accent,focusRing,warning,danger,scrim}` | Flatwork TV palette | `heading` also fills focused rows and pills |
| `fonts.ui`, `fonts.mono` | Geist, IBM Plex Mono | `{ family; package; }`; `fonts.sizes.*` per role |
| `focus.{scale,ring,offset,dimRest}` | 1.08, 4, 6, 0.55 | lift, ring width and gap, opacity of the rest of a row |
| `backdrop.{follow,scrim,blur}` | `"focus"`, 0.7, 24 | `fixed` always shows `background` |
| `scrim.{overlay,dialog}` | 0.35, 0.75 | dim behind sheets and dialogs |
| `radius.{card,sheet,key}` | 20, 28, 18 | |
| `sheet.{width,inset,padding}` | 960, 32, 44 | |
| `motion.{focus,backdrop,sheet}` | 180, 400, 240 ms | |
| `tile`, `iconSize`, `gap`, `boxArt` | 400×225, 128, 40, 260×347 | home tiles and library cards |
| `glyphStyle` | `"mono"` | button prompts in white, or `"color"` |

`appearance.background` (same options as the idle background: `type`,
`image`, `images`, `directory`, `video`, `fill`, `dim`, `blur`, …) shows
behind home and the menus when the focused item has no picture of its own.
Options of the earlier square design (`columns`, `alignment`, `borderWidth`,
`moonlight.cardHeight`, `background.panels`, …) are still accepted with a
warning; `tile.focusScale`, `focusWidth`, `fonts.serif` and
`moonlight.boxArtBackground.{dim,blur}` are renamed.

### In-app menu

While an app runs, a short press of Guide / PS (or `KEY_HOMEPAGE` on a
remote) opens a sheet over it: what is playing and for how long, the clock,
**Keep playing** (**Continue** for apps), **Suspend** and **Close**, and quick
settings that open their own sheets:
Controllers (or the player slots), Save / Load state, Sound, Network,
Bluetooth and, for a stream, Stream and Host. The app keeps running behind a
dim layer. Holding the button returns straight home (suspending the app
where it may be). The menu never opens on the launcher itself.

### Suspend and sleep

Home (or **Suspend** in the in-app menu) leaves the app running instead of
closing it. Its card on home darkens with a pause mark and the title (the
game, the track its player reports, or *Suspended*); A (or Menu on a library)
resumes it where it was, **X** closes it from home (games ask first). A
suspended stream is the game still running on the PC: the local client closes
and resuming reconnects. Per app:

```nix
apps = [ {
  # …
  suspend = {
    enable = true;           # false: the app can only be closed
    whileSuspended = "play"; # play (with sound) | mute | freeze (no CPU, resumes on the frame)
    exclusive = "game";      # one running app per group: starting another asks, then closes it
  };
} ];
behavior.suspend.max = 3;   # starting a 4th asks to close the oldest suspended app
```

The presets set `mute` + `game` for Moonlight, `freeze` + `game` for Dolphin
and `play` for Waydroid; web apps keep the default (`play`). A frozen unit is
paused with systemd's cgroup freezer; a muted one has every PipeWire stream of
its processes muted, also streams it opens later. While apps are suspended the
launcher takes the controllers on home, so they do not react to them. If a
suspended app exits by itself, its card goes back to normal with a
notification; after a launcher restart suspended apps are adopted again.

**Sleep** (`nl.jurrebuunk.HomeTheatre1.Sleep`, bound to a remote's power
button) shows the sleep screen straight over the app in front, which stays
in front: while asleep it plays, mutes or freezes as `whileSuspended` says
(a stream stays connected, muted). Any button wakes it straight back into
the app. The sleep screen lists every running app (what plays biggest) and
is darker than home (`behavior.idle.scrim`, default home's scrim + 0.12).
The automatic idle screen still only appears on home.

While something plays, the sleep (and idle) screen shows its title, artist,
art and progress bottom right. This comes from MPRIS on the session bus, so
it works for Spotify, browsers playing video, mpv and most players (not for
Android apps inside Waydroid). With `behavior.scraper.fanartKeyFile` the
screen behind it is the artist's (MusicBrainz → fanart.tv) or, with
`tmdbKeyFile`, the film's or show's background; else the art blurred, a
suspended app's sleep backdrop, then `behavior.idle.background`.
`behavior.idle.nowPlaying = { enable; fanart; }` turns either off.

An app can bring its own backdrop to home and the sleep screen:

```nix
backdrop = {
  image = ./living-room.jpg;     # or only:
  fanart.tv = 81189;             # fanart.tv art of a title you pick (movie = "tt…"; artist = "<mbid>")
  on = [ "home" "sleep" ];
};
```

```nix
behavior.overlay = {
  gamepadCodes = [ "BTN_MODE" "BTN_SELECT+BTN_START" ]; # buttons or combos
  keyboardCodes = [ "KEY_HOMEPAGE" "KEY_LEFTCTRL+KEY_M" ];
  dim = 0.5;
  grabControllers = true; # the app doesn't see button presses meant for the menu
};
```

Combos fire when they are released, so the app never keeps a stuck button.
`ToggleOverlay()` on the control API can back a compositor keybinding too.

**Controllers** lists the connected controllers in player order (lights and
battery). *Swap A / B buttons* flips confirm and back in the menus and is
passed to streams (`--swap-gamepad-buttons`); *Use controller as mouse* sets
moonlight-qt's own setting for the next stream. The launcher remembers these,
the stream settings and the last game per app in
`$XDG_STATE_HOME/home-theatre-launcher/prefs.json`.

### Custom button prompts

Xbox, PlayStation, keyboard and remote prompts are built in. For any other
remote or controller, add a custom input type with your own pictures (PNG or
SVG). It is matched by USB vendor/product id (in `/proc/bus/input/devices`)
and/or part of the device name:

```nix
behavior.input.devices.air-remote = {
  vendor = "1915";
  product = "1025";
  base = "remote";  # prompts for actions without a picture (hidden if the remote lacks them)
  invert = true;    # dark artwork, light on the dark theme
  glyphs = {
    select = ./remote/ok.png;
    back = ./remote/back.png;
    home = ./remote/home.png;
    menu = ./remote/menu.png;       # confirms text entry
    volumeDown = ./remote/volume-down.png;
    volumeUp = ./remote/volume-up.png; # with volumeDown: a "Volume" prompt on the Sound screen
  };
};
```

Actions are `select`, `back`, `home`, `delete`, `menu`, `alt`, `volumeUp` and
`volumeDown`. Only the prompts change: navigation still follows what the
device is (controller, keyboard or remote).

### Web apps

An app with `type = "web"` opens `web.url` full screen in the web runner
(`web/`): a Chromium-based browser in kiosk mode with its own profile per
app (`~/.local/share/home-theatre/<id>`). The D-pad, a remote or a
controller moves a focus ring drawn like the launcher's own (focus colour,
ring and offset, corners following the control), A / Enter activates, B /
Back closes dialogs or goes back. Command, ready window and stopping are
filled in.

```nix
services.home-theatre-launcher.web.browser = "${pkgs.google-chrome}/bin/google-chrome-stable"; # DRM video
services.home-theatre-launcher.apps = [
  { id = "npo-start"; label = "NPO Start"; type = "web"; web.url = "https://npo.nl/start"; }
];
```

### Game libraries

An app with `type = "library"` (an emulator, say) opens a row of the games in
its folders; a game starts as `command library.arguments`, with `{file}`
replaced by its path. Titles come from the file names without region tags; a
picture next to a game with the same name (`Mario Kart Wii (Europe).rvz` +
`Mario Kart Wii (Europe).jpg`) is its box art and fills the screen while the
game has focus. On home, A opens the library; **Continue** next to the
Library pill resumes the last game played.

`players` turns the in-app menu's Controllers tile into player slots (lights,
battery, an empty slot waits for a remote). `saveStates` adds Save state and
Load state: a sheet with the slots and when each was saved; picking one closes
the menu, gives the app focus back and runs the command with `{slot}`
replaced. The `lib.apps.dolphin` preset does all of this, pressing Dolphin's
own keys (Shift+F*n* saves, F*n* loads) with wtype:

```nix
(home-theatre-launcher.lib.apps.dolphin {
  inherit pkgs;
  directories = [ "/home/theatre/Games/Wii" ];
})
# which is roughly:
{
  id = "wii";
  label = "Nintendo Wii";
  icon = "builtin:wii";
  type = "library";
  command = [ "${pkgs.dolphin-emu}/bin/dolphin-emu" ];
  library = {
    directories = [ "/home/theatre/Games/Wii" ];
    extensions = [ "iso" "rvz" "wbfs" "gcm" "gcz" "ciso" "wia" ];
    arguments = [ "--batch" "--exec" "{file}" ];
  };
  players = 4;
  playersLabel = "Wii Remotes";
  saveStates = {
    slots = 6;
    save = [ "${pkgs.wtype}/bin/wtype" "-M" "shift" "-k" "F{slot}" "-m" "shift" ];
    load = [ "${pkgs.wtype}/bin/wtype" "-k" "F{slot}" ];
  };
}
```

When the game exits, the row is back with that game selected.

### Photos and files

`type = "files"` makes a tile for shares on the network: WebDAV, SMB or NFS,
each with its own login, always read only. A share with `gallery.enable`
opens on a gallery in time sections (month, year, day or event); the dates
come from folder names (`gallery.sections`), file names and EXIF. Any share
also has a folder view. Photos of every common kind open, iPhone ones
included (HEIC, Live Photos with their MOV, ProRAW), as do RAW files,
AVIF, JPEG XL and videos (MP4, MOV, MKV, …). Other files show greyed out at
the end of a folder; they do not open (`onlyMedia = true` on a share leaves
them out).

```nix
apps = [{
  id = "photos";
  label = "Photos";
  type = "files";
  icon = "material:folder-fill";
  files.shares = [
    {
      id = "nas";
      webdav.url = "https://nas.lan/dav";
      credentialsFile = "/var/lib/home-theatre-launcher/shares/nas.cred"; # username=… password=…, root 600
      gallery = { enable = true; folders = [ "Pictures/Gallery" ]; };
    }
    { id = "media"; smb = { host = "nas.lan"; share = "media"; }; }
  ];
}];
```

Remote keys: next to OK, Back and Home, the letters on a remote's keyboard
stand in for controller buttons: M is Menu, X is X (close), Y is Y; in
Files S starts a slideshow, I shows info, F the folders and G the gallery of
a folder. The mouse wheel works anywhere on a page; on home one notch moves
one row.

### Moonlight

An app with `type = "moonlight"` (the `lib.apps.moonlight` preset sets it)
opens a library instead of starting moonlight-qt's own interface:

- **Library:** the games of the selected host as box art in one row; the
  focused game's art fills the screen and its name is big on it. The game
  running on the PC carries a *Running* badge. **A** plays it: the stream
  starts as `moonlight stream <host> <app> <streamArguments> <stream settings>`
  and is supervised like any app. If another game runs on the PC, the
  launcher asks to quit it first. The host pill at the top switches between
  paired hosts; **Y** opens Hosts. A host that sleeps shows **Wake** and
  **Choose host** instead.
- **Hosts:** paired PCs with their address, the main host (★, opened first)
  and whether they are online (🔗) or asleep (☾). Expand one for **Wake**
  (Wake-on-LAN) or **Open**, **Main host** and **Remove**. PCs announcing
  themselves on the network (mDNS through Avahi) are listed under *Found on
  network*; **Add by address** takes an IP address or host name.
- **Pairing:** shows a PIN to enter on the PC (Sunshine's web UI or GeForce
  Experience) while moonlight-qt pairs in the background.
- **In-app menu during a stream:** shows the game and the PC and offers
  **Close**, which ends the stream *and* quits the game on the PC, or
  **Suspend**, which leaves the game running there to resume later.
  **Stream** sets resolution, frame rate, bitrate and on-screen statistics
  (they apply from the next connection; **Reconnect** restarts the stream now).
  **Host** switches to another game of the PC (quitting the current one
  there first) or goes to the other hosts.

Hosts are kept in moonlight-qt's own settings, so its regular interface sees
the same PCs. Status, app lists and box art come directly from the host's
GameStream / Sunshine API with moonlight's client certificate, and the host
certificate saved at pairing is pinned.

```nix
apps = [
  ((home-theatre-launcher.lib.apps.moonlight { inherit pkgs; }) // {
    streamArguments = [ "--resolution" "1920x1080" "--fps" "60" ];
  })
];
behavior.moonlight = {
  discovery = true;    # enables Avahi (mDNS) to find hosts
  refreshSeconds = 5;  # host status while the library is open
};
```

### Online game metadata

Game descriptions and wide backgrounds are optional and off by default.
Enable them in `services.home-theatre-launcher`:

```nix
behavior.scraper = {
  enable = true;
  language = "en"; # Wikipedia language for game descriptions; Steam uses English
  # steamGridDbKeyFile = "/run/secrets/steamgriddb-api-key";
  # fanartKeyFile = "/run/secrets/fanart-api-key"; # sleep screen backgrounds (see Suspend and sleep)
  # tmdbKeyFile = "/run/secrets/tmdb-api-key";     # … for films and shows
};
```

- **Moonlight:** matching Steam games get a short description and a wide
  background from the Steam store. Wikipedia supplies descriptions for
  games Steam can't describe. Desktop and Steam Big Picture have built-in
  descriptions instead. Box art still comes from the streaming PC.
- **Wii:** Wikipedia supplies descriptions. If no cover image sits next to
  the game, GameTDB supplies box art when the launcher can read the disc ID
  (e.g. from an ISO, RVZ or WBFS file). Local images take precedence.
- **Optional SteamGridDB:** adds wide backgrounds for Wii games and for
  streamed games without a Steam background. Generate an API key in
  [SteamGridDB](https://www.steamgriddb.com/) under **Preferences → API**.
  Put it in a file readable only by the launcher user (or through a secrets
  manager) and set `steamGridDbKeyFile` to the quoted absolute path. Don't put
  the key itself in the Nix config or store.

Lookups send game titles to Steam, Wikipedia or SteamGridDB and disc IDs to
GameTDB; they don't upload game files. Results are cached under
`$XDG_CACHE_HOME/home-theatre-launcher/info/` (`~/.cache` by default). If a
match is unavailable, the library still works with its existing artwork.

### Sound

The speaker icon in the status row (and **Sound** in the in-app menu) shows
the volume of the current output and every output PipeWire offers: the TV
over HDMI, a soundbar, Bluetooth headphones (with their battery). Selecting
one makes it the default; playing audio follows it. Remote / keyboard volume
keys work everywhere, also inside apps, and show a volume bar at the bottom.

```nix
behavior.sound = {
  labels = { "alsa_output.pci-0000_00_1f.3.hdmi-stereo" = "TV"; }; # HDMI is "TV" by default
  hidden = [ "loopback" ];
  step = 5;
  maxVolume = 100;
};
```

### Notifications

Short notices at the top centre, at most three, that slide down from the
top edge and pop away, on their own click-through
surface above everything (home, apps and the in-app menu) without dimming
anything:

- Bluetooth devices connecting / disconnecting (with battery),
- controller battery: low (20 %, shown once) and critical (10 %, red,
  repeats every 5 minutes),
- Wi-Fi connected / lost and the Ethernet cable plugged / unplugged,
- the sound output switching (also when headphones disconnect and audio falls back).

Thresholds and timing are in `behavior.notifications`.

### Controller auto-off

`behavior.input.controllerIdleMinutes = 15;` turns a Bluetooth controller off
after 15 minutes without use, also while an app or stream runs, to save its
battery. Only buttons and sticks / triggers past the deadzone count as use, so
a controller lying on the table does not stay awake. It is disconnected, which
powers it off; its Home / PS button reconnects it. The default 0 keeps
controllers on.

### Network screen

Select the network icon in the status row. Without NetworkManager the screen
is read-only: every Ethernet and Wi-Fi interface with its address, gateway,
DNS and link speed, read from the kernel. With
`behavior.network.networkmanager = true` the module enables NetworkManager
and a polkit rule for the launcher user, and the screen can:

- turn Wi-Fi on/off, scan, connect (password via the on-screen keyboard or a
  physical keyboard), join hidden networks, disconnect and forget;
- switch Ethernet between Automatic (DHCP) and Manual IPv4 (address/prefix,
  gateway, DNS).

A wrong password is reported as such and never saved. Switching an existing
machine to NetworkManager can give it a different DHCP lease, so enable it
when you can reach the machine another way.

### App options

Each entry in `apps` accepts these fields:

| option | meaning |
|---|---|
| `type` | `app` (default), `moonlight` (the tile opens the game streaming library), `library` (a row of game files) or `web` (a page in the web runner, `web.url`) |
| `streamArguments` | Moonlight only: extra `moonlight stream` options |
| `id`, `label`, `description`, `icon` | identity; `icon` is `material:<name>` (any [Material Symbol](https://fonts.google.com/icons)), `builtin:stream` / `tv` / `android` / `android-tv` / `wii` / `gamepad` / `desktop` / `cast` / `music` / `movie` / `web`, or a path to an SVG/PNG |
| `backdrop` | picture behind home while the tile has focus (path or `builtin:lake` / `dusk`) |
| `library.*`, `players`, `playersLabel`, `saveStates.*` | game libraries: see [Game libraries](#game-libraries) |
| `command`, `environment`, `workingDirectory` | argv executed directly (no shell) in a transient unit `htl-app-<id>.service` |
| `ready.window.appId` / `appIdRegex` / `titleRegex` / `any` | ready when a matching Wayland window is mapped |
| `ready.dbusName` | ready when this session-bus name appears |
| `exitWhen.unitExit` / `windowClosed` / `dbusNameLost` | what counts as the app having ended; `windowClosed` waits 2 s for a replacement window first (the `moonlight` and `waydroid` presets turn it off and track the process) |
| `systemUnits` | system units started before the app and stopped (and verified stopped) after it |
| `stopCommand` | command run before stopping the app unit (e.g. `waydroid session stop`) |
| `timeouts.start` / `timeouts.stop` | bounded start and stop; stopping escalates to SIGKILL for the whole cgroup |
| `hooks.preStart` / `hooks.postStop` / `hooks.timeout` | optional argv hooks |

`appearance` exposes every colour, font and size token from the design. All
sizes are in px at 1920×1080 and are multiplied by `uiScale`. `behavior`
covers input mappings, Bluetooth, the internet check, the clock and the
compositor. See `nix/module.nix` for every option and its default.

## How it works

- **Lifecycle:** `launcher → launching → running → closing → launcher`, plus
  error states. Only one app runs at a time, and repeated activation is
  ignored. "Ready" means the configured window or bus name has appeared, not
  just that the process started. Exiting, crashing, or holding **Home**
  returns to the launcher.
- **Stopping:** the launcher runs the stop command, stops the app unit
  (systemd kills the whole cgroup), stops the app's system units, and then
  checks that all of them are gone. If something is still running after the
  stop budget, it shows *"… is still closing"* with **Stop again** (SIGKILL)
  and blocks further launches until cleanup succeeds.
- **Launcher restarts:** if the launcher process restarts, it adopts a
  still-running app. When nothing is running, it stops any app system units
  that were left active, so no Android container stays behind the home
  screen.
- **On top of apps:** the launcher is a layer-shell overlay, so
  *Starting…* and *Closing…* stay above the app. It unmaps while an app runs.
- **Input:** the launcher reads controllers through evdev (read-only; only
  grabbed while the in-app menu is open). Holding Home works inside apps, controllers can navigate the
  launcher, and the button prompts follow the last-used device (Xbox,
  PlayStation, Wii Remote, keyboard or remote).
- **Wii Remotes:** pair them in the Bluetooth menu (press the red sync
  button). Held upright: D-pad moves, A selects, B goes back, 1 deletes,
  2 is the alternative action, + confirms text, Home as on other
  controllers. libinput is told to ignore them, so their arrow keys don't
  also reach the focused window.
- **Bluetooth:** uses BlueZ over D-Bus with its own pairing agent. It
  supports adapter selection, power, scanning with a timeout, pair (confirm
  passkey, display code, or enter PIN), connect/disconnect, trust/untrust and
  forget. Trust is only granted through the explicit checkbox.
- **Internet:** the indicator checks Ethernet carrier, then the default
  route, then DNS, then an HTTPS request with an expected status. The checks
  are timer driven and never block the UI or app launches.
- **Control API:** `nl.jurrebuunk.HomeTheatre1` on the session bus provides
  `Launch(s)`, `Home()`, `OpenBluetooth()`, `OpenNetwork()`, `ToggleOverlay()`, `EnterIdle()`,
  `SoundOutputs`, `SetSoundOutput(s)`, `SetVolume(i)`, `VolumeStep(i)`, `Notifications`,
  `Wake()`, the Moonlight calls (`OpenMoonlight`, `MoonlightHosts`, `MoonlightFound`,
  `MoonlightApps`, `MoonlightStream(ss)`, `MoonlightStopPlaying`, `Session`), the network calls (`NetworkInterfaces`, `WifiNetworks`,
  `WifiScan`, `WifiConnect(ss)`, `WifiConnectStatus`, `SetIpv4(sssss)`) and
  the `State` / `Idle` / `OverlayOpen` / `Volume` properties. The VM tests use it, and it can also back
  a compositor keybinding.

## Development

```sh
nix develop                      # toolchain
cmake -S launcher -B launcher/build -G Ninja -DWLR_PROTOCOLS_DIR=$(nix eval --raw nixpkgs#wlr-protocols)/share/wlr-protocols
ninja -C launcher/build && (cd launcher/build && ctest)

nix run .#demo                   # windowed demo: fake apps, Bluetooth and network
nix run .#vm                     # the whole session in a VM (see below)
./launcher/build/home-theatre-launcher --screenshot bluetooth:/tmp/bt.png [--glyphs playstation]
nix flake check                  # package + unit tests + the NixOS VM tests
```

Screenshot views: `home`, `starting`, `closing`, `error-start`, `error-stop`,
`bluetooth`, `pairing`, `bt-no-adapter`, `network-wifi`, `network-password`,
`network-ethernet`, `idle`, `idle-image`, `sound`, `notifications`, `volume`,
`moonlight`, `moonlight-hosts`, `moonlight-pair`, `moonlight-asleep`,
`library`, `overlay`, `overlay-wii`, `overlay-close`, `overlay-controllers`,
`overlay-players`, `overlay-saves`, `overlay-stream-settings`,
`overlay-stream-host`, `overlay-bluetooth`, `overlay-network`, `overlay-sound`.
The README images in `docs/screenshots/` are made this way (fonts via
`FONTCONFIG_FILE` with Geist and IBM Plex Mono). With Qt's software renderer
(as in these screenshots) box art has square corners and nothing is blurred.

### Try it in a VM

```sh
nix run .#vm
```

boots the complete session (greetd → labwc → launcher) in a QEMU window at
1920×1080, with demo content: a fake game streaming PC with nine games and
box art (and an unpaired *Office PC* to pair), a Wii-style library whose
"emulator" is a terminal — the save / load key presses from the in-app menu
show up in it — and an Android TV stand-in with a system unit, so closing shows
its steps. Use the keyboard: arrows, Enter (A), Escape (B), F2 (Y), Delete
(X), Menu; **Home** (or Guide on a passed-through controller) opens the
in-app menu. The VM's disk is
`~/.local/state/home-theatre-launcher/demo-vm.qcow2`; delete it to start
fresh. The guest renders in software, so it runs anywhere, but without blur
and with square box-art corners (the TV's GPU does both).

The `vm-demo` check boots the same configuration and walks through it
(library, a game with a save state, a stream with its menu, Android TV
closing) with screenshots.

The `vm-network` check runs the Network screen against a real NetworkManager
and a simulated Wi-Fi access point (`mac80211_hwsim` + hostapd): scanning, a
rejected wrong password, connecting, manual/automatic IPv4, and the idle
timer.

The `vm-moonlight` check runs the library against fake GameStream hosts (a
small Python server with HTTPS client certificates): host status, apps, box
art, the running-app badge, mDNS discovery, a stream with its arguments, Stop
playing (the game is quit on the host) and disconnecting with Home over D-Bus (it keeps running).

## Verify on the real machine

These can only be confirmed with real hardware:

- Moonlight's Wayland app_id (`com.moonlight_stream.Moonlight`).
- Pairing with a real Sunshine / GeForce Experience host (moonlight-qt does
  the handshake; the VM test covers everything after it), and Wake-on-LAN.
- How Waydroid's full UI behaves with the preset (session bus name
  `id.waydro.Session`). Check that `waydroid status` shows the container
  stopped after returning home.
- Controller Guide-button codes over Bluetooth. `BTN_MODE` and
  `KEY_HOMEPAGE` are both mapped by default; Xbox controllers may need
  `hardware.xpadneo`.

## Third-party assets

- Material Symbols Rounded (Google, weight 300), Apache-2.0: `launcher/assets/icons`, `launcher/assets/apps`
  (`launcher/assets/LICENSE-material-symbols.txt`). To refresh or remap them, run
  `scripts/vendor-material-icons.sh [version]`.
- Controller and keyboard glyphs: Kenney *Input Prompts*, CC0 (`launcher/assets/glyphs/LICENSE-kenney.txt`).
