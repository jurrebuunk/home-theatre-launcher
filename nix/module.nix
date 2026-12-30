{ self }:
{ config, lib, pkgs, ... }:

let
  inherit (lib) mkOption mkEnableOption mkIf mkDefault types literalExpression;
  cfg = config.services.home-theatre-launcher;

  color = types.strMatching "^#[0-9a-fA-F]{6}$";
  pos = types.ints.positive;
  nonneg = types.ints.unsigned;
  argv = types.listOf types.str;

  opt = type: default: description: mkOption { inherit type default description; };

  fraction = types.addCheck types.number (x: x >= 0 && x <= 1) // { description = "number in [0, 1]"; };
  blurPx = types.addCheck types.number (x: x >= 0 && x <= 64) // { description = "number in [0, 64]"; };
  focusScale = types.addCheck types.number (x: x >= 1 && x <= 1.5) // { description = "number in [1, 1.5]"; };
  picture = types.either types.path (types.strMatching "^(/.*|builtin:[a-z-]+)$");

  # A background: colour, picture, slideshow or video, dimmed and blurred.
  backgroundOptions = { what, dim, image ? null, video ? true }: {
    type = opt (types.enum ([ "color" "image" "slideshow" ] ++ lib.optional video "video")) (if image == null then "color" else "image") "${what}.";
    color = opt (types.nullOr color) null "Background colour (default: appearance.colors.background).";
    image = mkOption {
      type = types.nullOr picture;
      default = image;
      example = "builtin:lake";
      description = "Picture for `type = \"image\"`: a path, or a bundled photo: `builtin:lake` or `builtin:dusk`.";
    };
    images = mkOption {
      type = types.listOf picture;
      default = [ ];
      description = "Pictures for `type = \"slideshow\"` (shown before those in `directory`).";
    };
    directory = opt (types.nullOr types.str) null ''
      Directory with pictures (jpg, png, webp, …) for the slideshow. Must be
      readable by the launcher user.
    '';
    interval = opt pos 30 "Seconds per slideshow picture.";
    fadeMs = opt nonneg 1500 "Cross-fade between pictures.";
    shuffle = opt types.bool false "Shuffle the slideshow.";
    fill = opt (types.enum [ "cover" "contain" ]) "cover" "Crop to fill the screen, or fit inside it.";
    dim = opt fraction dim "Darkens pictures/video (0 = none, 1 = black).";
    blur = opt blurPx 0 "Blur strength for pictures/video: 0 (sharp) to 64 (strongest), scaled with the screen like px.";
  } // lib.optionalAttrs video {
    video = mkOption {
      type = types.nullOr (types.either types.path types.str);
      default = null;
      description = "Looping video for `type = \"video\"` (path or URL).";
    };
    muted = opt types.bool true "Play the video without sound.";
  };

  usbId = types.strMatching "^[0-9a-fA-F]{4}$";
  glyphActions = [ "select" "back" "home" "delete" "menu" "alt" "volumeUp" "volumeDown" ];
  deviceModule = {
    options = {
      vendor = opt (types.nullOr usbId) null "USB vendor id in hex, e.g. `\"1915\"` (see `lsusb` or /proc/bus/input/devices).";
      product = opt (types.nullOr usbId) null "USB product id in hex. Needs `vendor`.";
      name = opt (types.nullOr types.str) null "Part of the input device name (case-insensitive), as an alternative or extra match.";
      base = opt (types.enum [ "xbox" "playstation" "wii" "keyboard" "remote" ]) "remote" "Built-in prompts for actions without a picture; a base without the button hides the prompt.";
      invert = opt types.bool false "Invert the pictures' colours, for dark artwork on the dark theme.";
      glyphs = lib.genAttrs glyphActions (action: opt (types.nullOr (types.either types.path (types.strMatching "^/.*"))) null
        "Picture (PNG or SVG) for the `${action}` prompt.");
    };
  };

  deviceJson = id: d: dropNulls {
    inherit id;
    inherit (d) vendor product name base invert;
    glyphs = lib.mapAttrs (_: g: if builtins.isPath g then "${g}" else g) (dropNulls d.glyphs);
  };

  backdropModule = {
    options = {
      image = opt (types.nullOr picture) null "The picture (also the fallback while fanart.tv has none yet).";
      fanart = {
        movie = opt (types.nullOr types.str) null "fanart.tv film: an IMDb (`tt…`) or TMDB id.";
        tv = opt (types.nullOr (types.either types.int types.str)) null "fanart.tv show: its TheTVDB id.";
        artist = opt (types.nullOr types.str) null "fanart.tv artist: a MusicBrainz artist id.";
      };
      on = opt (types.listOf (types.enum [ "home" "sleep" ])) [ "home" "sleep" ] ''
        Where it shows: behind home while the tile has focus, and/or on the
        sleep screen while the app runs (unless what plays brings its own).
      '';
    };
  };

  # One share of a Files app. Exactly one of webdav.url, smb.host, nfs or path.
  galleryFolder = types.either types.str (types.submodule {
    options = {
      path = mkOption { type = types.str; description = "Folder relative to the share."; };
      recursive = opt types.bool true "Include its subfolders.";
      exclude = opt (types.listOf types.str) [ ] ''Globs relative to the share left out, e.g. `[ "**/raw" ]`.'';
    };
  });
  shareModule = {
    options = {
      id = mkOption {
        type = types.strMatching "^[a-z0-9][a-z0-9-]*$";
        description = "Stable identifier (names its mount).";
      };
      label = opt (types.nullOr types.str) null "Name on its card (default: the id).";
      webdav.url = opt (types.nullOr types.str) null "WebDAV address, e.g. `\"https://nas.lan/dav\"`. Mounted read-only with rclone.";
      smb = {
        host = opt (types.nullOr types.str) null "SMB server.";
        share = opt (types.nullOr types.str) null "SMB share name.";
        version = opt (types.nullOr types.str) null "SMB protocol version (`vers=`), e.g. `\"3.0\"`.";
      };
      nfs = opt (types.nullOr types.str) null "NFS export, e.g. `\"nas.lan:/export/photos\"`.";
      path = opt (types.nullOr types.str) null "A folder that is already there (local disk, own mount) instead.";
      browse = opt (types.listOf types.str) [ ] ''
        Folder view: only these folders at the top of the share, e.g.
        `[ "Afbeeldingen" "Video's" ]`. Empty: everything.
      '';
      onlyMedia = opt types.bool false ''
        Folder view shows only pictures, videos and folders; other files
        (documents, archives, …) are left out instead of greyed out.
      '';
      credentialsFile = opt (types.nullOr types.str) null ''
        WebDAV / SMB login: a file on the TV (root only, mode 600, never in the
        Nix store) with `username=…` and `password=…` lines.
      '';
      gallery = {
        enable = opt types.bool false "Open this share on a gallery of its pictures and videos, in time sections.";
        folders = opt (types.listOf galleryFolder) [ ] ''
          What the gallery shows: folders relative to the share (with their
          subfolders), or `{ path; recursive; exclude; }`. Empty: the whole share.
        '';
        sections = opt (types.nullOr (types.listOf types.str)) null ''
          Folder names → date and title, tried in order, e.g.
          `"{year}/{year}-{month}-{day} {title}"`. Tokens: `{year}` `{month}`
          `{day}` `{title}` `{any}`, and `**` for any number of folders. Null:
          common layouts. File names (IMG_20240603…) and EXIF fill the gaps.
        '';
      };
    };
  };

  appModule = { config, ... }: {
    options = {
      id = mkOption {
        type = types.strMatching "^[a-z0-9][a-z0-9-]*$";
        description = "Stable identifier (also names the systemd unit `htl-app-<id>.service`).";
      };
      label = mkOption { type = types.str; description = "Tile label."; };
      type = opt (types.enum [ "app" "moonlight" "library" "web" "files" ]) "app" ''
        `app` launches `command`. `web`: opens `web.url` full screen in the
        launcher's web runner (a Chromium-based browser in kiosk mode, moved
        with the D-pad / a controller and showing the launcher's focus ring);
        `command`, the ready window and stopping are filled in. `moonlight`: `command` is moonlight-qt; the
        tile opens the Moonlight library (hosts, box art, pairing, Wake-on-LAN)
        and streams start as `command stream <host> <app> streamArguments`.
        `library`: the tile opens a row of the game files in `library.directories`;
        a game starts as `command library.arguments` with `{file}` replaced.
        `files`: the tile opens `files.shares` (pictures, videos, folders);
        nothing is started.
      '';
      web = {
        url = opt (types.nullOr types.str) null "Web only: the page to open, e.g. `\"https://www.youtube.com/tv\"`.";
        browser = opt (types.nullOr types.str) null ''
          Web only: browser executable for this app (default: `web.browser`).
        '';
        profile = opt (types.nullOr (types.strMatching "^[A-Za-z0-9_-][A-Za-z0-9._-]*$")) null ''
          Web only: browser profile folder under `~/.local/share/home-theatre/`
          (cookies and logins live there). Default: the app id.
        '';
        arguments = opt (types.listOf types.str) [ ] ''
          Web only: extra browser options, e.g. `[ "--use-angle=gl" ]`.
        '';
      };
      files.shares = opt (types.listOf (types.submodule shareModule)) [ ] ''
        Files only: the shares behind the tile, in order. Read only: the TV
        never changes anything on them.
      '';
      streamArguments = opt (types.listOf types.str) [ ] ''
        Moonlight only: extra `moonlight stream` options, e.g. `[ "--resolution" "1920x1080" "--fps" "60" ]`.
      '';
      library = {
        directories = opt (types.listOf types.str) [ ] ''
          Library only: folders searched (with subfolders) for games. Must be
          readable by the launcher user. A picture next to a game with the same
          name (`Game.rvz` + `Game.jpg`/`.png`) is its box art.
        '';
        extensions = opt (types.listOf types.str) [ ] "Library only: game file extensions, e.g. `[ \"iso\" \"rvz\" ]`.";
        arguments = opt (types.listOf types.str) [ "{file}" ] ''
          Library only: appended to `command` to start a game; `{file}` is the game's path.
        '';
      };
      description = opt (types.nullOr types.str) null "Supporting text (shown in error details).";
      icon = mkOption {
        type = types.nullOr (types.either types.path (types.strMatching "^(/.*|builtin:[a-z-]+|material:[a-z0-9_]+(-fill)?)$"));
        default = null;
        example = "material:sports_esports";
        description = ''
          App icon. One of:
          - `material:<name>`: any Material Symbols icon (Sharp, weight 300), e.g. `material:movie`
            (names as on fonts.google.com/icons);
          - `builtin:<name>`: bundled `stream`, `tv`, `android`, `gamepad`, `desktop`, `cast`,
            `music`, `movie`, `web`;
          - a path to an SVG (drawn in the theme colour) or PNG.
          Null uses a generic icon.
        '';
      };
      backdrop = mkOption {
        type = types.nullOr (types.either picture (types.submodule backdropModule));
        default = null;
        example = literalExpression ''{ fanart.tv = 81189; on = [ "home" "sleep" ]; }'';
        description = ''
          Picture that fills the screen behind home while this tile has focus
          (a path, or `builtin:lake` / `builtin:dusk`). Libraries
          show the last played game's art instead. It also shows on the sleep
          screen while the app runs (a game shows its own background there).
          As an attribute set it can take the picture from fanart.tv (a film,
          show or artist you pick; needs `behavior.scraper.fanartKeyFile`) and
          choose where it shows (`on`).
        '';
      };
      suspend = {
        enable = opt types.bool true ''
          Home (or Suspend in the in-app menu) leaves the app running behind
          home, like a console: its card shows it and A resumes it. False: the
          app can only be closed. For a stream the game keeps running on the PC.
        '';
        whileSuspended = opt (types.enum [ "play" "mute" "freeze" ]) "play" ''
          While suspended (or asleep): `play` keeps running with sound (music,
          video), `mute` keeps running silently, `freeze` pauses every process
          (no CPU; it resumes where it was, e.g. an emulator).
        '';
        exclusive = opt (types.nullOr (types.strMatching "^[a-z0-9-]+$")) null ''
          Group of apps that do not run side by side, e.g. `"game"`: starting
          one asks, then closes the suspended one of the same group.
        '';
      };
      players = opt nonneg 0 ''
        Local multiplayer console (e.g. 4 for the Wii): the in-app menu shows
        the player slots with lights and battery instead of the controller list.
      '';
      playersLabel = opt types.str "Players" "Name of the player slots in the in-app menu, e.g. `\"Wii Remotes\"`.";
      saveStates = {
        slots = opt (types.ints.between 0 10) 0 "Save state slots in the in-app menu (0 = none).";
        save = opt argv [ ] ''
          Command that saves to slot `{slot}` in the running app, e.g. a key press:
          `[ "''${pkgs.wtype}/bin/wtype" "-M" "shift" "-k" "F{slot}" "-m" "shift" ]`.
          It runs once the menu has closed and the app has focus again.
        '';
        load = opt argv [ ] "Command that loads slot `{slot}`, e.g. `[ \"…/wtype\" \"-k\" \"F{slot}\" ]`.";
      };
      command = mkOption {
        type = types.nonEmptyListOf types.str;
        example = literalExpression ''[ "''${pkgs.moonlight-qt}/bin/moonlight" ]'';
        description = "argv executed directly (no shell). argv[0] must be an absolute path.";
      };
      environment = opt (types.attrsOf types.str) { } "Extra environment variables.";
      workingDirectory = opt (types.nullOr types.str) null "Working directory.";
      systemUnits = opt (types.listOf types.str) [ ] ''
        System units started before the app and stopped (and verified stopped)
        after it, e.g. a container service. The launcher user is allowed to
        start/stop exactly these units through polkit.
      '';
      stopCommand = opt (types.nullOr argv) null
        "Command run (bounded by timeouts.stop) before the app's unit is stopped.";
      ready = {
        window = {
          appId = opt (types.nullOr types.str) null "Ready when a window with this Wayland app_id is mapped.";
          appIdRegex = opt (types.nullOr types.str) null "Ready when a window app_id matches this regex.";
          titleRegex = opt (types.nullOr types.str) null "Ready when a window title matches this regex.";
          any = opt types.bool false "Ready when any new window appears.";
        };
        dbusName = opt (types.nullOr types.str) null "Ready when this name appears on the session bus.";
      };
      exitWhen = {
        unitExit = opt types.bool true "Return home when the app process exits.";
        windowClosed = opt (types.nullOr types.bool) null
          "Return home when the ready window closes (default: true if a window rule is set).";
        dbusNameLost = opt (types.nullOr types.bool) null
          "Return home when ready.dbusName disappears (default: true if set).";
      };
      timeouts = {
        start = opt pos 30 "Seconds until the app must be ready.";
        stop = opt pos 10 "Seconds for a graceful stop before SIGKILL.";
      };
      hooks = {
        preStart = opt (types.nullOr argv) null "Command run before starting; failure aborts the launch.";
        postStop = opt (types.nullOr argv) null "Command run after a complete stop.";
        timeout = opt pos 15 "Seconds allowed per hook.";
      };
    };

    # A web app: the runner with the page, its window as the app and a polite
    # close (logins can replace windows, so the browser process owns the app).
    config = lib.mkMerge [
    # Files: its videos play full screen in mpv (GPU decoding, a large
    # read-ahead buffer for network shares); Back or Home stops.
    (mkIf (config.type == "files") {
      command = mkDefault [
        "${pkgs.mpv}/bin/mpv" "--fs" "--force-window=immediate" "--gpu-api=opengl" "--keep-open=no" "--hwdec=auto-safe"
        "--vd-lavc-skiploopfilter=nonref" "--vd-lavc-fast=yes"
        "--cache=yes" "--demuxer-max-bytes=400MiB" "--demuxer-readahead-secs=60"
        "--cache-pause-initial=yes" "--cache-pause-wait=3" "--input-default-bindings=yes"
        "--input-conf=${mpvInput}" "--osd-bar-align-y=0.9" "--"
      ];
      icon = mkDefault "builtin:files";
      ready.window.appId = mkDefault "mpv";
      suspend.enable = mkDefault false;
    })
    (mkIf (config.type == "web") {
      command = mkDefault ([ "${lib.getExe cfg.web.package}" ] ++ config.web.arguments);
      icon = mkDefault "builtin:web";
      environment = {
        HTL_WEB_APP_ID = config.id;
        HTL_WEB_URL = if config.web.url == null then "" else config.web.url;
        HTL_WEB_BROWSER = if config.web.browser != null then config.web.browser else cfg.web.browser;
        HTL_WEB_THEME = webTheme;
        HTL_WEB_BUSCTL = "${pkgs.systemd}/bin/busctl";
      } // lib.optionalAttrs (config.web.profile != null) { HTL_WEB_PROFILE = config.web.profile; };
      ready.window.appId = mkDefault config.id;
      exitWhen = { unitExit = mkDefault true; windowClosed = mkDefault false; };
      stopCommand = mkDefault [ "${pkgs.wlrctl}/bin/wlrctl" "toplevel" "close" "app_id:${config.id}" ];
      timeouts = { start = mkDefault 60; stop = mkDefault 15; };
    })
    ];
  };

  # The launcher's focus look for web pages (see web/core.cjs).
  webTheme = builtins.toJSON {
    ring = cfg.appearance.colors.focusRing;
    width = cfg.appearance.focus.ring * cfg.appearance.uiScale;
    offset = cfg.appearance.focus.offset * cfg.appearance.uiScale;
    radius = cfg.appearance.radius.card * cfg.appearance.uiScale;
    ms = cfg.appearance.motion.focus;
  };

  fontModule = family: package: {
    options = {
      family = opt types.str family "Font family name.";
      package = opt (types.nullOr types.package) package "Package providing the font.";
    };
  };

  # Full Material Symbols set (Apache-2.0) for `icon = "material:<name>"`.
  materialSymbols = pkgs.fetchzip {
    url = "https://registry.npmjs.org/@material-symbols/svg-300/-/svg-300-0.48.3.tgz";
    hash = "sha256-SBm8wdT6AhI2Q0LR9LQTnp56enwFp93WxUyJOidvvp8=";
  };

  a = cfg.appearance;
  b = cfg.behavior;
  dropNulls = lib.filterAttrsRecursive (_: v: v != null);

  # Files shares: where each is mounted and what kind it is.
  shareKind = s: if s.webdav.url != null then "webdav" else if s.smb.host != null then "smb"
                 else if s.nfs != null then "nfs" else "local";
  sharePath = app: s: if s.path != null then s.path else "/mnt/home-theatre/${app.id}-${s.id}";
  shareJson = app: s: {
    inherit (s) id;
    label = if s.label != null then s.label else s.id;
    path = sharePath app s;
    kind = shareKind s;
    inherit (s) onlyMedia browse;
    gallery = {
      inherit (s.gallery) enable;
      folders = map (f: if builtins.isString f then f else { inherit (f) path recursive exclude; }) s.gallery.folders;
    } // lib.optionalAttrs (s.gallery.sections != null) { inherit (s.gallery) sections; };
  };
  allShares = lib.concatMap (app: if app.type == "files" then map (s: { inherit app s; }) app.files.shares else [ ]) cfg.apps;
  mountedShares = kind: lib.filter (x: x.s.path == null && shareKind x.s == kind) allShares;
  # Remote / controller keys in the video player.
  mpvInput = pkgs.writeText "htl-mpv-input.conf" ''
    ENTER cycle pause
    KP_ENTER cycle pause
    SPACE cycle pause
    ESC quit
    BS quit
    GO_BACK quit
    LEFT seek -10
    RIGHT seek 10
    UP seek 60
    DOWN seek -60
  '';

  # rclone mount of a WebDAV share, login from the credentials file.
  webdavMount = pkgs.writeShellScript "htl-webdav-mount" ''
    set -eu
    mkdir -p "$MP"
    user=""; pass=""
    if [ -n "''${CRED:-}" ] && [ -r "$CRED" ]; then
      while IFS='=' read -r k v || [ -n "$k" ]; do
        case "$k" in username|user) user="$v" ;; password|pass) pass="$v" ;; esac
      done < "$CRED"
    fi
    if [ -n "$user" ]; then export RCLONE_WEBDAV_USER="$user"; fi
    if [ -n "$pass" ]; then RCLONE_WEBDAV_PASS="$(printf '%s' "$pass" | rclone obscure -)"; export RCLONE_WEBDAV_PASS; fi
    exec rclone mount :webdav: "$MP" --config /dev/null --webdav-url "$URL" --read-only --allow-other \
      --uid "$(id -u "$OWNER")" --gid "$(id -g "$OWNER")" --umask 0222 \
      --dir-cache-time 30m --poll-interval 0 --vfs-cache-mode minimal \
      --buffer-size 2M --vfs-read-chunk-size 256K --contimeout 10s --timeout 60s
  '';

  appJson = app: dropNulls {
    library = if app.type == "library" then app.library else null;
    files = if app.type == "files" then { shares = map (shareJson app) app.files.shares; } else null;
    inherit (app) id label type streamArguments description command environment workingDirectory systemUnits
      stopCommand ready exitWhen timeouts hooks players playersLabel saveStates suspend;
    backdrop = let bd = app.backdrop; pic = p: if p == null then null else if builtins.isPath p then "${p}" else p; in
      if bd == null then null
      else if builtins.isAttrs bd && !(lib.isDerivation bd) && bd ? on then {
        image = pic bd.image;
        fanart = lib.mapAttrs (_: toString) (dropNulls bd.fanart);
        inherit (bd) on;
      }
      else pic bd;
    icon = if app.icon == null then null
           else if builtins.isPath app.icon then "${app.icon}"
           else if lib.hasPrefix "material:" app.icon
           then "${materialSymbols}/rounded/${lib.removePrefix "material:" app.icon}.svg"
           else app.icon;
  };

  idleImage = img: if builtins.isPath img then "${img}" else img;
  idleBg = b.idle.background;
  menuBg = a.background;
  backgroundJson = bg: dropNulls ((removeAttrs bg [ "image" "images" "video" "panels" ]) // {
    image = if bg.image == null then null else idleImage bg.image;
    images = map idleImage bg.images;
    video = if (bg.video or null) == null then null else idleImage bg.video;
  });

  # AirPlay: UxPlay runs all the time (htl-airplay.service); while a phone
  # plays, the hidden app "airplay" is in front or suspended like any app.
  ap = cfg.airplay;
  airplayPkgs = pkgs.callPackage ./airplay.nix { };
  airplayArgs = [ "${airplayPkgs.uxplay}/bin/uxplay" "-n" ap.name "-nh" "-p" "-fs" "-vs" "waylandsink"
    # No "sRGB fix": it converts frames to 24-bit RGB, whose stride the
    # compositor rejects ("Invalid stride"), killing UxPlay's Wayland connection.
    "-srgb" "no"
    # Decoded frames stay on the GPU (DMABuf into waylandsink): software
    # conversion of 1080p was too slow for a smooth picture on this CPU.
    "-vc" "vapostproc"
    # No frozen last frame left on screen when the phone stops.
    "-nofreeze"
    "-s" "1920x1080@60" "-hls" "-nc" "no" ] ++ lib.optionals ap.pin [ "-pin" "-reg" ] ++ ap.extraArguments;
  airplayApp = {
    id = "airplay";
    label = "AirPlay";
    type = "app";
    hidden = true;
    description = "From an iPhone or iPad";
    icon = "builtin:cast";
    command = [ "${airplayPkgs.helper}/bin/htl-airplay" "session" ];
    environment = airplayPkgs.environment;
    # Ready once it shows the phone over MPRIS; mirroring and video bring
    # UxPlay's window to the front, music has none.
    ready = {
      # UxPlay's video window: app_id "uxplay" (its program name).
      window = { appIdRegex = "^(uxplay|\\.uxplay-wrapped|org\\.gstreamer\\.wayland)$"; optional = true; };
      dbusName = "org.mpris.MediaPlayer2.airplay";
    };
    exitWhen = { unitExit = true; windowClosed = false; dbusNameLost = true; };
    timeouts = { start = 15; stop = 10; };
    suspend = { enable = true; whileSuspended = "play"; };
  };

  configJson = pkgs.writeText "home-theatre-launcher.json" (builtins.toJSON {
    version = 1;
    apps = map appJson cfg.apps ++ lib.optional ap.enable airplayApp;
    inherit (cfg) sections;
    appearance = {
      inherit (a) colors uiScale safeMargin safeMarginVertical iconSize gap boxArt glyphStyle focus backdrop
        scrim radius sheet motion;
      cursor = { inherit (a.cursor) hideAfter; };
      tile = { inherit (a.tile) width height; }; # not the renamed tile.focusScale
      background = backgroundJson menuBg;
      fonts = {
        ui = a.fonts.ui.family;
        mono = a.fonts.mono.family;
        inherit (a.fonts) sizes;
      };
    };
    behavior = {
      input = b.input // { devices = lib.mapAttrsToList deviceJson b.input.devices; };
      bluetooth = dropNulls b.bluetooth;
      internet = dropNulls b.internet;
      clock = dropNulls b.clock;
      network = { inherit (b.network) scanDuration; };
      overlay = b.overlay;
      notifications = b.notifications;
      moonlight = b.moonlight;
      scraper = dropNulls b.scraper;
      suspend = b.suspend;
      sound = b.sound // { pactl = "${pkgs.pulseaudio}/bin/pactl"; };
      idle = {
        inherit (b.idle) enable timeout showStatus nowPlaying;
        scrim = b.idle.scrim;
        background = backgroundJson idleBg;
      };
    };
  });

  # Validated again by the application itself at build time.
  checkedConfig = pkgs.runCommand "home-theatre-launcher-config.json" { } ''
    export QT_QPA_PLATFORM=offscreen HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR
    ${cfg.package}/bin/home-theatre-launcher --check-config --config ${configJson}
    cp ${configJson} $out
  '';

  allSystemUnits = lib.unique (lib.concatMap (app: app.systemUnits) cfg.apps);

  rendererEnv = lib.optionalString (b.compositor.renderer != "auto") "WLR_RENDERER=${b.compositor.renderer}";

  labwcDir = "home-theatre-launcher/labwc";

  sessionScript = pkgs.writeShellScript "home-theatre-session" ''
    export XDG_SESSION_TYPE=wayland
    export XDG_CURRENT_DESKTOP=labwc
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (k: v: "export ${k}=${lib.escapeShellArg v}") b.compositor.environment)}
    ${pkgs.labwc}/bin/labwc -C /etc/${labwcDir}
    status=$?
    # Compositor gone: stop the launcher and any app before the next session.
    ${pkgs.systemd}/bin/systemctl --user stop home-theatre-launcher.service 'htl-app-*' 'htl-airplay.service' || true
    exit $status
  '';

  autostart = pkgs.writeShellScript "home-theatre-autostart" ''
    # DISPLAY: labwc's Xwayland, for X11-only apps (e.g. Dolphin).
    ${pkgs.systemd}/bin/systemctl --user import-environment WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE
    ${pkgs.dbus}/bin/dbus-update-activation-environment --systemd WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE
    ${b.compositor.extraAutostart}
    ${pkgs.systemd}/bin/systemctl --user restart home-theatre-launcher.service
  '';

  # Cursor theme for labwc (it draws the cursor for clients using
  # cursor-shape-v1) and for Qt clients that load it themselves.
  cursorTheme = pkgs.callPackage ./cursors { };
  cursorEnv = lib.optionalAttrs a.cursor.enable {
    XCURSOR_THEME = "FlatworkTV";
    XCURSOR_SIZE = toString a.cursor.size;
    XCURSOR_PATH = "${cursorTheme}/share/icons:/run/current-system/sw/share/icons";
  };

  rcXml = ''
    <?xml version="1.0"?>
    <labwc_config>
      <core><gap>0</gap></core>
      <focus><followMouse>no</followMouse></focus>
      <keyboard>
        <repeatRate>25</repeatRate>
        <repeatDelay>600</repeatDelay>
        <!-- A no-op binding stops labwc from loading its default keybinds. -->
        <keybind key="W-F24"><action name="None"/></keybind>
      </keyboard>
      <libinput>
        ${lib.concatMapStrings (n: ''
        <device category="${lib.escapeXML n}"><sendEventsMode>no</sendEventsMode></device>
        '') b.compositor.ignoredPointerDevices}
      </libinput>
      <mouse>
        <context name="Root">
          <mousebind button="Right" action="Press"><action name="None"/></mousebind>
        </context>
      </mouse>
      <windowRules>
        <windowRule identifier="*" serverDecoration="no">
          <action name="Maximize"/>
        </windowRule>
      </windowRules>
    </labwc_config>
  '';
  # Options of the square design (before Flatwork TV) that have no meaning
  # now: still accepted, with a warning, so existing configurations evaluate.
  ignored = path: { config, ... }: {
    options.services.home-theatre-launcher.appearance = lib.setAttrByPath path (mkOption {
      type = types.nullOr types.anything;
      default = null;
      visible = false;
    });
    config.warnings = lib.optional (lib.getAttrFromPath path config.services.home-theatre-launcher.appearance != null)
      "services.home-theatre-launcher.appearance.${lib.concatStringsSep "." path} has no effect in the Flatwork TV design; remove it.";
  };
  renamed = from: to: lib.mkRenamedOptionModule
    ([ "services" "home-theatre-launcher" "appearance" ] ++ from)
    ([ "services" "home-theatre-launcher" "appearance" ] ++ to);
in
{
  imports = [
    (renamed [ "fonts" "serif" ] [ "fonts" "ui" ])
    (renamed [ "tile" "focusScale" ] [ "focus" "scale" ])
    (renamed [ "focusWidth" ] [ "focus" "ring" ])
    (renamed [ "focusOffset" ] [ "focus" "offset" ])
    (renamed [ "transitionMs" ] [ "motion" "focus" ])
    (renamed [ "moonlight" "boxArtBackground" "dim" ] [ "backdrop" "scrim" ])
    (renamed [ "moonlight" "boxArtBackground" "blur" ] [ "backdrop" "blur" ])
  ] ++ map ignored [
    [ "columns" ] [ "alignment" ] [ "statusRowHeight" ] [ "statusIconSize" ] [ "borderWidth" ]
    [ "buttonHeight" ] [ "rowHeight" ] [ "tile" "padding" ] [ "moonlight" "cardHeight" ] [ "moonlight" "focusScale" ]
    [ "moonlight" "boxArtBackground" "enable" ] [ "moonlight" "boxArtBackground" "fadeMs" ]
    [ "background" "panels" ]
  ];

  options.services.home-theatre-launcher = {
    enable = mkEnableOption "the Home Theatre TV launcher";

    package = mkOption {
      type = types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.home-theatre-launcher;
      defaultText = literalExpression "home-theatre-launcher.packages.\${system}.default";
      description = "The launcher package.";
    };

    web = {
      package = mkOption {
        type = types.package;
        default = self.packages.${pkgs.stdenv.hostPlatform.system}.home-theatre-web;
        defaultText = literalExpression "home-theatre-launcher.packages.\${system}.home-theatre-web";
        description = "The web app runner (apps with `type = \"web\"`).";
      };
      browser = mkOption {
        type = types.str;
        default = "${pkgs.chromium}/bin/chromium";
        defaultText = literalExpression ''"''${pkgs.chromium}/bin/chromium"'';
        example = literalExpression ''"''${pkgs.google-chrome}/bin/google-chrome-stable"'';
        description = ''
          Chromium-based browser for web apps. Sites with DRM video (Widevine)
          need Google Chrome.
        '';
      };
    };

    user = opt types.str "theatre" "Dedicated non-root user running the session.";
    createUser = opt types.bool true "Create the user (no password, groups input/video/render/audio).";

    airplay = {
      enable = mkEnableOption ''
        AirPlay from an iPhone or iPad (UxPlay): screen mirroring, music (with
        cover art, on the sleep screen too) and YouTube app video. A phone that
        starts playing comes to the front (over another app it asks first) and
        can be suspended and resumed like any app. Opens the AirPlay ports in
        the firewall and publishes the TV over mDNS (Avahi)
      '';
      name = opt types.str "Home Theatre" "Name the TV has in the phone's AirPlay and Screen Mirroring lists.";
      pin = opt types.bool true ''
        A new device must type a 4-digit code shown on the TV once; known
        devices are remembered (in the launcher user's ~/.uxplay.register).
      '';
      extraArguments = opt (types.listOf types.str) [ ] "Extra UxPlay options, e.g. `[ \"-vsync\" \"no\" ]`.";
    };

    apps = mkOption {
      type = types.listOf (types.submodule appModule);
      default = [ ];
      example = literalExpression ''
        [
          (home-theatre-launcher.lib.apps.moonlight { inherit pkgs; })
          (home-theatre-launcher.lib.apps.waydroid { inherit pkgs; })
          { id = "kodi"; label = "Kodi"; command = [ "''${pkgs.kodi-wayland}/bin/kodi" ];
            ready.window.appId = "kodi"; }
        ]
      '';
      description = "Ordered apps shown as tiles. Any application can be added; nothing is built in.";
    };

    sections = mkOption {
      type = types.listOf (types.submodule {
        options = {
          id = mkOption { type = types.strMatching "[a-z0-9][a-z0-9-]*"; description = "Section id."; };
          label = mkOption { type = types.str; description = "Heading above the row."; };
          apps = mkOption { type = types.listOf types.str; description = "App ids, in order."; };
        };
      });
      default = [ ];
      example = literalExpression ''
        [
          { id = "games"; label = "Games"; apps = [ "moonlight" "wii" ]; }
          { id = "watch"; label = "Watch"; apps = [ "ziggo" "npo" ]; }
        ]
      '';
      description = ''
        Rows on home, top to bottom; each row scrolls sideways. Apps not in any
        section go to a last "Apps" row. Empty: one row with every app.
      '';
    };

    appearance = {
      theme = opt (types.enum [ "flatwork-tv" ]) "flatwork-tv" ''
        Look of the launcher. Flatwork TV: the focused item's artwork fills the
        screen, focus lifts and rings, pills for actions, rounded cards for
        content, sheets for menus.
      '';
      colors = {
        bg = opt color "#1b1818" "Page background.";
        sheet = opt color "#1b1818" "Menu sheets and dialogs.";
        card = opt color "#221e1e" "Resting tiles and box art without a picture.";
        raised = opt color "#2a2525" "Rows, buttons and quick settings inside sheets.";
        line = opt color "#3a3434" "Outlines, tracks and empty slots.";
        heading = opt color "#ece9e9" "Titles; also the fill of focused rows and pills.";
        text = opt color "#c4c1c1" "Body text.";
        muted = opt color "#9a9595" "Supporting text and labels.";
        faint = opt color "#6e6868" "Disabled / inactive.";
        accent = opt color "#8aa1a8" "Identity colour: focused tiles, icons, the current choice.";
        focusRing = opt color "#ece9e9" "Focus ring.";
        success = opt color "#8fae9a" "Success.";
        warning = opt color "#c2a27d" "Warnings (low battery, offline).";
        danger = opt color "#c97070" "Errors and destructive actions.";
        scrim = opt color "#1b1818" "Colour of the dim layer over pictures and apps.";
      };
      fonts = {
        ui = mkOption {
          type = types.submodule (fontModule "Geist" pkgs.geist-font);
          default = { };
          description = "Interface font (titles, labels, buttons).";
        };
        mono = mkOption {
          type = types.submodule (fontModule "IBM Plex Mono" pkgs.ibm-plex);
          default = { };
          description = "Facts, values and the clock.";
        };
        sizes = {
          hero = opt pos 112 "Big titles on the picture.";
          display = opt pos 64 "Dialog headings.";
          title = opt pos 44 "Sheet titles.";
          item = opt pos 28 "Rows and buttons.";
          body = opt pos 26 "Supporting sentences.";
          meta = opt pos 22 "Small facts above titles (mono capitals).";
          clock = opt pos 34 "Clock.";
          value = opt pos 20 "Technical values.";
          code = opt pos 96 "Pairing codes.";
          idleClock = opt pos 280 "Idle screen clock.";
          idleDate = opt pos 48 "Idle screen date.";
        };
      };
      focus = {
        scale = opt focusScale 1.08 "How much focused tiles and box art grow (1 = not at all).";
        ring = opt nonneg 4 "Focus ring width.";
        offset = opt nonneg 6 "Gap between an element and its focus ring.";
        dimRest = opt fraction 0.55 "Opacity of the unfocused tiles of a focused row.";
      };
      backdrop = {
        follow = opt (types.enum [ "focus" "fixed" ]) "focus" ''
          `focus`: the focused app's or game's picture fills the screen behind home
          and the libraries. `fixed`: always `appearance.background`.
        '';
        scrim = opt fraction 0.7 "Dim layer over the backdrop picture.";
        blur = opt blurPx 24 "Blur of the backdrop picture (0–64; box art is small, blur hides that).";
      };
      scrim = {
        overlay = opt fraction 0.35 "Dim layer behind menu sheets.";
        dialog = opt fraction 0.75 "Dim layer behind dialogs (errors).";
      };
      radius = {
        card = opt nonneg 20 "Corner radius of tiles, rows and cards.";
        sheet = opt nonneg 28 "Corner radius of sheets and dialogs.";
        key = opt nonneg 18 "Corner radius of keyboard keys.";
      };
      sheet = {
        width = opt pos 960 "Width of menu sheets.";
        inset = opt nonneg 32 "Distance of sheets from the screen edges.";
        padding = opt nonneg 44 "Padding inside sheets.";
      };
      motion = {
        focus = opt nonneg 180 "Focus lift (ms).";
        backdrop = opt nonneg 400 "Backdrop cross-fade (ms).";
        sheet = opt nonneg 240 "Sheets (ms).";
      };
      uiScale = mkOption {
        type = types.addCheck types.number (x: x > 0 && x <= 4) // { description = "number in (0, 4]"; };
        default = 1.0;
        description = "Multiplier for every size (sizes are px at 1920×1080).";
      };
      cursor = {
        enable = opt types.bool true "Use the Flatwork TV cursor theme (round balls) for the session and the launcher.";
        size = opt pos 64 "Cursor size in px (the theme has 32, 48, 64, 96 and 128).";
        hideAfter = opt pos 3 "Seconds without mouse movement before the launcher hides the cursor.";
      };
      safeMargin = opt nonneg 96 "Horizontal safe margin.";
      safeMarginVertical = opt nonneg 54 "Vertical safe margin.";
      tile = {
        width = opt pos 400 "Home tile width.";
        height = opt pos 225 "Home tile height.";
      };
      iconSize = opt pos 128 "Icon size on home tiles.";
      gap = opt nonneg 40 "Gap between home tiles.";
      boxArt = {
        width = opt pos 260 "Box art card width in the libraries.";
        height = opt pos 347 "Box art card height.";
        gap = opt nonneg 36 "Gap between box art cards.";
      };
      glyphStyle = opt (types.enum [ "color" "mono" ]) "mono" "Controller button prompts in colour or white.";
      background = backgroundOptions { what = "Picture behind home and the menus when the focused item has none"; dim = 0.0; image = "builtin:lake"; };
    };

    behavior = {
      input = {
        confirmButton = opt (types.enum [ "south" "east" ]) "south" "Controller confirm button (the other one is Back).";
        homeHoldMs = opt pos 1000 "How long Home must be held (works inside apps).";
        repeatDelayMs = opt pos 400 "Controller navigation repeat delay.";
        repeatIntervalMs = opt pos 120 "Controller navigation repeat interval.";
        stickDeadzone = opt (types.addCheck types.number (x: x > 0 && x < 1)) 0.5 "Analog stick deadzone (0–1).";
        controllerIdleMinutes = opt nonneg 0 ''
          Turn off a Bluetooth controller after this many minutes without use (buttons,
          or sticks / triggers past the deadzone), also while an app runs, to save its
          battery. It is disconnected, which powers it off; press its Home/PS button to
          reconnect. 0 keeps controllers on.
        '';
        gamepadHomeCodes = opt (types.listOf types.str) [ "BTN_MODE" "KEY_HOMEPAGE" ] "evdev codes acting as Home on controllers.";
        keyboardHomeCodes = opt (types.listOf types.str) [ "KEY_HOMEPAGE" "KEY_HOME" ] "evdev codes acting as Home on keyboards/remotes.";
        keys = {
          select = opt (types.listOf types.str) [ "Return" "Enter" "Space" "Select" ] "Qt key names for Select.";
          back = opt (types.listOf types.str) [ "Escape" "Back" "Backspace" ] "Qt key names for Back.";
        };
        defaultGlyphs = opt (types.enum [ "xbox" "playstation" "wii" "keyboard" "remote" ]) "xbox" "Prompts before any input.";
        devices = mkOption {
          type = types.attrsOf (types.submodule deviceModule);
          default = { };
          example = literalExpression ''
            {
              air-remote = {
                vendor = "1915";
                product = "1025";
                invert = true;
                glyphs = { select = ./remote/ok.png; back = ./remote/back.png; volumeUp = ./remote/volume-up.png; };
              };
            }
          '';
          description = ''
            Custom input types: button prompts with your own pictures for a
            specific remote or controller, matched by USB id and/or name.
            Actions without a picture use the prompts of `base`.
            Navigation is unchanged; only the prompts differ.
          '';
        };
      };
      bluetooth = {
        enable = opt types.bool true "Bluetooth menu and BlueZ/PipeWire setup.";
        adapter = opt (types.nullOr types.str) null "Preferred adapter, e.g. hci0.";
        discoveryTimeout = opt pos 30 "Seconds a scan runs.";
        pairingTimeout = opt pos 60 "Seconds to answer a pairing prompt.";
        agentCapability = opt (types.enum [ "DisplayOnly" "DisplayYesNo" "KeyboardOnly" "NoInputNoOutput" "KeyboardDisplay" ]) "KeyboardDisplay" "BlueZ agent capability.";
      };
      internet = {
        interface = opt types.str "eth0" "Ethernet interface whose reachability is shown.";
        url = opt types.str "https://www.google.com/generate_204" "HTTPS probe URL.";
        expectStatus = opt pos 204 "Expected HTTP status.";
        dnsHost = opt (types.nullOr types.str) null "Host resolved first (default: host of url).";
        timeout = opt pos 5 "Seconds per DNS/HTTPS step.";
        interval = opt pos 30 "Seconds between checks while online.";
        offlineInterval = opt pos 5 "Seconds between checks while offline.";
      };
      network = {
        networkmanager = opt types.bool false ''
          Manage Ethernet and Wi-Fi from the Network screen through NetworkManager
          (enables `networking.networkmanager` and lets the launcher user change
          connections). Without it the screen shows the interfaces read-only.
          Switching an existing host to NetworkManager can change its DHCP lease.
        '';
        scanDuration = opt pos 10 "Seconds a Wi-Fi scan runs.";
      };
      sound = {
        enable = opt types.bool true "Sound screen, volume keys and the volume indicator (PipeWire).";
        labels = opt (types.attrsOf types.str) { } ''
          Names for outputs by sink name, e.g.
          `{ "alsa_output.pci-0000_00_1f.3.hdmi-stereo" = "TV"; }`. HDMI outputs are called "TV" by default.
        '';
        hidden = opt (types.listOf types.str) [ ] "Hide outputs whose sink name contains any of these strings.";
        step = opt pos 5 "Volume step (percent) for volume keys and Left/Right.";
        maxVolume = opt (types.ints.between 1 150) 100 "Highest volume the launcher sets.";
        volumeKeys = opt types.bool true "Handle remote/keyboard volume keys everywhere (also inside apps).";
      };
      suspend = {
        max = opt nonneg 3 ''
          Most apps suspended at once (0 = no limit). Starting another app while
          this many wait asks to close the oldest first. Streams do not count:
          they run on their host.
        '';
      };
      moonlight = {
        discovery = opt types.bool true ''
          Find Moonlight hosts on the network (mDNS through Avahi, which is
          enabled for it) so they can be paired from the Hosts page.
        '';
        refreshSeconds = opt pos 5 "How often the library checks its hosts (online, running app) while open.";
        pairTimeout = opt pos 180 "Seconds to wait for the PIN to be entered on the host.";
      };
      scraper = {
        enable = mkEnableOption ''
          game metadata lookups (sends game titles and Wii disc IDs to third-party services)
        '';
        language = opt (types.strMatching "^[a-z][a-z0-9]*(-[a-z0-9]+)*$") "en" ''
          Wikipedia language code for game descriptions, e.g. `"en"` or `"nl"`.
          Steam descriptions use English regardless of this setting.
        '';
        steamGridDbKeyFile = opt (types.nullOr (types.strMatching "^/.+")) null ''
          Optional absolute path (as a quoted string) to a runtime file containing
          a SteamGridDB API key. Keep the key outside the Nix store and make the
          file readable by the launcher user. Only the path goes into the generated config.
        '';
        fanartKeyFile = opt (types.nullOr (types.strMatching "^/.+")) null ''
          Runtime file with a fanart.tv API key (kept like the SteamGridDB key).
          Enables backgrounds for what plays on the sleep screen (artists through
          MusicBrainz, films and shows through TMDB) and fanart.tv app backdrops.
          Sends the artist and title of what plays to these services.
        '';
        tmdbKeyFile = opt (types.nullOr (types.strMatching "^/.+")) null ''
          Runtime file with a TMDB API key: lets the sleep screen find films and
          shows by their title (music needs no key).
        '';
      };
      notifications = {
        enable = opt types.bool true ''
          Notifications above everything (also over apps and the in-app menu, without dimming):
          Bluetooth devices connecting, controller battery, Wi-Fi / Ethernet links, sound output changes.
        '';
        timeoutMs = opt pos 4000 "How long a notification stays (critical ones twice as long).";
        batteryLow = opt (types.ints.between 0 100) 20 "Controller battery warning (shown once per discharge).";
        batteryCritical = opt (types.ints.between 0 100) 10 "Critical controller battery (repeats).";
        criticalRepeatMinutes = opt pos 5 "Repeat interval of the critical battery notification.";
      };
      overlay = {
        enable = opt types.bool true ''
          In-app menu over a running app (Resume, Bluetooth, Network, Close app).
          The app keeps running, dimmed, behind it. Never opens on the launcher.
        '';
        gamepadCodes = opt (types.listOf types.str) [ "BTN_MODE" ] ''
          Controller buttons that open/close the menu: evdev names, or combos
          such as `"BTN_SELECT+BTN_START"`. A button that is also a Home code
          opens the menu on a short press; holding it still returns home.
        '';
        keyboardCodes = opt (types.listOf types.str) [ "KEY_HOMEPAGE" ] ''
          Keyboard / remote keys (or combos like `"KEY_LEFTCTRL+KEY_M"`) that open/close the menu.
        '';
        dim = mkOption {
          type = types.addCheck types.number (x: x >= 0 && x <= 1) // { description = "number in [0, 1]"; };
          default = 0.5;
          description = "How much the running app is darkened behind the menu.";
        };
        grabControllers = opt types.bool true ''
          While the menu is open, take controllers exclusively so the app behind
          it does not also react to the buttons.
        '';
      };
      idle = {
        enable = opt types.bool true "Show the idle screen (clock over a background) after `timeout`.";
        timeout = opt pos 300 "Seconds without input on the launcher before the idle screen appears.";
        scrim = opt (types.nullOr fraction) null ''
          How much the sleep / idle screen darkens its picture (0–1). Null: a step
          darker than home (`appearance.backdrop.scrim` + 0.12).
        '';
        nowPlaying = {
          enable = opt types.bool true ''
            Show what plays (MPRIS: title, artist, art, progress) on the sleep / idle screen.
          '';
          fanart = opt types.bool true ''
            Its background from fanart.tv (needs `behavior.scraper.fanartKeyFile`); sleep screen only.
          '';
        };
        showStatus = opt types.bool true "Bluetooth / network icons in the top-right corner.";
        background = backgroundOptions { what = "Idle screen background"; dim = 0.25; image = "builtin:dusk"; };
      };
      clock = {
        format = opt types.str "HH:mm" "Qt date/time format.";
        dateFormat = opt types.str "dddd d MMMM" "Qt date format of the idle screen's date line.";
        locale = opt types.str "en_GB" "Locale for day and month names.";
        timeZone = opt (types.nullOr types.str) null "IANA time zone (default: system).";
      };
      compositor = {
        renderer = opt (types.enum [ "auto" "gles2" "vulkan" "pixman" ]) "auto" "wlroots renderer.";
        environment = opt (types.attrsOf types.str) { } "Extra environment for the compositor session.";
        extraAutostart = opt types.lines "" "Shell lines run at session start (e.g. wlr-randr output setup).";
        ignoredPointerDevices = opt (types.listOf types.str) [
          "Wireless Controller Touchpad"                          # DualSense / DualShock 4 over Bluetooth
          "DualSense Wireless Controller Touchpad"                # DualSense over USB
          "Sony Interactive Entertainment Wireless Controller Touchpad" # DualShock 4 over USB
        ] ''
          Input devices (names as in `libinput list-devices`) that do not move
          the cursor, e.g. controller touchpads. Games that read the device
          themselves (Moonlight) still get it.
        '';
      };
    };

    session.enable = opt types.bool true ''
      Boot straight into the launcher: greetd autologin for `user` running a
      single persistent labwc. Disable to integrate with your own session.
    '';
  };

  config = mkIf cfg.enable {
    assertions =
      let ids = map (x: x.id) cfg.apps;
      in [
        {
          assertion = lib.length ids == lib.length (lib.unique ids);
          message = "services.home-theatre-launcher.apps: duplicate ids in ${toString ids}";
        }
        {
          assertion = let placed = lib.concatMap (s: s.apps) cfg.sections;
                      in lib.all (id: lib.elem id ids) placed && lib.length placed == lib.length (lib.unique placed);
          message = "services.home-theatre-launcher.sections: every app must exist and be in at most one section";
        }
      ] ++ map (app: {
        assertion = lib.hasPrefix "/" (lib.head app.command);
        message = "services.home-theatre-launcher.apps.${app.id}.command: argv[0] must be an absolute path";
      }) cfg.apps
      ++ map ({ app, s }: {
        assertion = lib.length (lib.filter (x: x != null) [ s.webdav.url s.smb.host s.nfs s.path ]) == 1
          && (s.smb.host == null || s.smb.share != null);
        message = "services.home-theatre-launcher.apps.${app.id}.files.shares.${s.id}: set exactly one of webdav.url, smb (host + share), nfs or path";
      }) allShares
      ++ map (app: {
        assertion = app.type != "web" || app.web.url != null;
        message = "services.home-theatre-launcher.apps.${app.id}: type = \"web\" needs web.url";
      }) cfg.apps;

    environment.etc."home-theatre-launcher/config.json".source = checkedConfig;

    # Files shares, read only: SMB and NFS mount on first use; WebDAV through rclone.
    fileSystems = lib.listToAttrs (map ({ app, s }: lib.nameValuePair (sharePath app s) {
      device = if shareKind s == "smb" then "//${s.smb.host}/${s.smb.share}" else s.nfs;
      fsType = if shareKind s == "smb" then "cifs" else "nfs";
      options = [ "ro" "noauto" "nofail" "_netdev" "nosuid" "nodev" "noexec"
                  "x-systemd.automount" "x-systemd.idle-timeout=600" "x-systemd.mount-timeout=15" ]
        ++ (if shareKind s == "smb" then
              [ "uid=${cfg.user}" "file_mode=0444" "dir_mode=0555" "iocharset=utf8" "echo_interval=10" ]
              ++ (if s.credentialsFile != null then [ "credentials=${s.credentialsFile}" ] else [ "guest" ])
              ++ lib.optional (s.smb.version != null) "vers=${s.smb.version}"
            else [ "soft" "timeo=50" "retrans=2" ]);
    }) (mountedShares "smb" ++ mountedShares "nfs"));
    boot.supportedFilesystems = lib.optional (mountedShares "smb" != [ ]) "cifs"
      ++ lib.optional (mountedShares "nfs" != [ ]) "nfs";
    programs.fuse.userAllowOther = mkIf (mountedShares "webdav" != [ ]) true;
    systemd.services = lib.listToAttrs (map ({ app, s }: lib.nameValuePair "htl-share-${app.id}-${s.id}" {
      description = "Home theatre share ${if s.label != null then s.label else s.id} (WebDAV, read only)";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      path = [ "/run/wrappers" pkgs.rclone pkgs.coreutils ];
      environment = {
        URL = s.webdav.url;
        MP = sharePath app s;
        CRED = if s.credentialsFile != null then s.credentialsFile else "";
        OWNER = cfg.user;
      };
      serviceConfig = {
        Type = "notify";
        ExecStart = webdavMount;
        ExecStopPost = "-/run/wrappers/bin/fusermount3 -uz ${sharePath app s}";
        Restart = "on-failure";
        RestartSec = 30;
      };
    }) (mountedShares "webdav"));
    environment.etc."${labwcDir}/rc.xml".text = rcXml;
    environment.etc."${labwcDir}/menu.xml".text = ''<?xml version="1.0"?><openbox_menu></openbox_menu>'';
    environment.etc."${labwcDir}/autostart" = { source = autostart; mode = "0755"; };
    environment.etc."${labwcDir}/environment".text = ''
      XDG_CURRENT_DESKTOP=labwc
      QT_QPA_PLATFORM=wayland
      ${rendererEnv}
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (k: v: "${k}=${v}") cursorEnv)}
    '';
    environment.systemPackages = lib.optional a.cursor.enable cursorTheme;

    users.users.${cfg.user} = mkIf cfg.createUser {
      isNormalUser = true;
      extraGroups = [ "input" "video" "render" "audio" ];
      hashedPassword = mkDefault "!";
    };

    fonts.packages = lib.filter (p: p != null) [ a.fonts.ui.package a.fonts.mono.package ];
    hardware.graphics.enable = mkDefault true;
    security.polkit.enable = true;
    services.dbus.enable = true;

    security.polkit.extraConfig = lib.mkMerge [
      (mkIf (allSystemUnits != [ ]) ''
      // home-theatre-launcher: start/stop only the system units its apps declare.
      polkit.addRule(function (action, subject) {
        var units = ${builtins.toJSON allSystemUnits};
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            subject.user == ${builtins.toJSON cfg.user} &&
            units.indexOf(action.lookup("unit")) >= 0 &&
            ["start", "stop"].indexOf(action.lookup("verb")) >= 0) {
          return polkit.Result.YES;
        }
      });
      '')
      (mkIf b.network.networkmanager ''
      // home-theatre-launcher: the Network screen may scan, toggle Wi-Fi and edit connections.
      polkit.addRule(function (action, subject) {
        var allowed = [
          "org.freedesktop.NetworkManager.network-control",
          "org.freedesktop.NetworkManager.enable-disable-wifi",
          "org.freedesktop.NetworkManager.wifi.scan",
          "org.freedesktop.NetworkManager.settings.modify.system",
          "org.freedesktop.NetworkManager.settings.modify.own"
        ];
        if (subject.user == ${builtins.toJSON cfg.user} && allowed.indexOf(action.id) >= 0) {
          return polkit.Result.YES;
        }
      });
      '')
    ];
    networking.networkmanager.enable = mkIf b.network.networkmanager true;

    # Moonlight hosts announce themselves over mDNS; AirPlay announces the TV.
    services.avahi = lib.mkMerge [
      (mkIf (b.moonlight.discovery && lib.any (app: app.type == "moonlight") cfg.apps) {
        enable = mkDefault true;
        openFirewall = mkDefault true;
      })
      (mkIf ap.enable {
        enable = true;
        openFirewall = true;
        publish = { enable = true; userServices = true; };
      })
    ];
    # UxPlay with -p: TCP 7000, 7001, 7100 and UDP 6000, 6001, 7011.
    networking.firewall = mkIf ap.enable {
      allowedTCPPorts = [ 7000 7001 7100 ];
      allowedUDPPorts = [ 6000 6001 7011 ];
    };

    systemd.user.services.htl-airplay = mkIf ap.enable {
      description = "Home Theatre AirPlay receiver (UxPlay)";
      unitConfig.ConditionUser = cfg.user;
      environment = airplayPkgs.environment // {
        # Haswell-era i965 is not on GStreamer's VA allow list.
        GST_VA_ALL_DRIVERS = "1";
        # HTTPS for YouTube video (HLS): GIO's TLS backend.
        GIO_EXTRA_MODULES = "${pkgs.glib-networking}/lib/gio/modules";
      };
      serviceConfig = {
        ExecStart = lib.escapeShellArgs ([ "${airplayPkgs.helper}/bin/htl-airplay" "receiver" "--" ] ++ airplayArgs);
        Restart = "always";
        RestartSec = 2;
      };
    };

    # Keep BlueZ running (and the menu usable) even before an adapter is attached.
    boot.kernelModules = lib.optional b.bluetooth.enable "bluetooth";
    hardware.bluetooth = mkIf b.bluetooth.enable {
      enable = mkDefault true;
      powerOnBoot = mkDefault true;
      settings.General = {
        Privacy = mkDefault "device";
        JustWorksRepairing = mkDefault "always";
        FastConnectable = mkDefault true;
      };
    };
    # Wii Remotes (hid-wiimote) send arrow keys besides gamepad buttons, so
    # libinput would also hand them to the focused window as a keyboard. The
    # launcher reads them itself, like other controllers.
    services.udev.extraRules = ''
      SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="Nintendo Wii Remote*", ENV{LIBINPUT_IGNORE_DEVICE}="1"
    '';
    security.rtkit.enable = mkDefault true;
    services.pipewire = {
      enable = mkDefault true;
      alsa.enable = mkDefault true;
      pulse.enable = mkDefault true;
      wireplumber.enable = mkDefault true;
      # The X11 bell module crashes PipeWire when Xwayland goes away; a TV has no bell.
      extraConfig.pipewire."90-home-theatre-no-x11-bell" = {
        "context.properties"."module.x11.bell" = false;
      };
    };

    systemd.user.services.home-theatre-launcher = {
      description = "Home Theatre launcher";
      wants = lib.optional ap.enable "htl-airplay.service";
      unitConfig = {
        ConditionUser = cfg.user;
        StartLimitIntervalSec = 0;
      };
      path = [ pkgs.systemd ];
      environment = {
        QT_QPA_PLATFORM = "wayland";
        XDG_CURRENT_DESKTOP = "labwc";
      } // cursorEnv;
      serviceConfig = {
        ExecStart = "${cfg.package}/bin/home-theatre-launcher --config /etc/home-theatre-launcher/config.json";
        Restart = "always";
        RestartSec = 1;
        # Video decoding for the idle screen needs more headroom.
        MemoryMax = if b.idle.background.type == "video" || a.background.type == "video" then "1G" else "512M";
      };
    };

    services.greetd = mkIf cfg.session.enable {
      enable = true;
      restart = true;
      settings = {
        initial_session = { command = "${sessionScript}"; user = cfg.user; };
        default_session = { command = "${sessionScript}"; user = cfg.user; };
      };
    };
  };
}
