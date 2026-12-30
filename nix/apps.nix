# Ready-made app definitions for services.home-theatre-launcher.apps.
# They are plain attribute sets: use them as-is, override fields with `//`,
# or write your own entries for any other application.
{
  # Moonlight game streaming: the tile opens the library of the paired hosts'
  # apps; a stream runs `moonlight stream <host> <app>`.
  moonlight = { pkgs, package ? pkgs.moonlight-qt }: {
    id = "moonlight";
    label = "Game streaming";
    description = "Stream games from the PC";
    icon = "builtin:stream";
    type = "moonlight";
    command = [ "${package}/bin/moonlight" ];
    ready.window.appId = "com.moonlight_stream.Moonlight";
    # Its menu window is replaced by the stream window (and by error dialogs):
    # the stream ends when the process does.
    exitWhen.windowClosed = false;
    timeouts = { start = 30; stop = 10; };
    # Suspend disconnects: the game keeps running on the PC, nothing runs here.
    suspend = { whileSuspended = "mute"; exclusive = "game"; };
  };

  # Android through Waydroid's full UI. The session runs inside the managed
  # process; the container service is started on demand and stopped again
  # (session *and* container) before returning home.
  waydroid = { pkgs, package ? pkgs.waydroid, id ? "android-tv", label ? "Android TV" }: {
    inherit id label;
    description = "Apps and streaming services";
    icon = "builtin:android-tv";
    command = [ "${package}/bin/waydroid" "show-full-ui" ];
    systemUnits = [ "waydroid-container.service" ];
    stopCommand = [ "${package}/bin/waydroid" "session" "stop" ];
    ready = {
      dbusName = "id.waydro.Session";
      window.any = true;
    };
    # Android may recreate its surface while booting; track the session instead.
    exitWhen.windowClosed = false;
    timeouts = { start = 90; stop = 30; };
    # Video and music keep playing behind home and on the sleep screen.
    suspend.whileSuspended = "play";
  };

  # Dolphin (Wii / GameCube) as a game library: the tile shows the games in
  # `directories` as box art (a picture next to a game with the same name),
  # four player slots, and six save state slots in the in-app menu, which
  # press Dolphin's own save / load keys (Shift+F1…F6 / F1…F6) through wtype.
  dolphin = { pkgs, package ? pkgs.dolphin-emu, directories, id ? "wii", label ? "Nintendo Wii",
              extensions ? [ "iso" "rvz" "wbfs" "gcm" "gcz" "ciso" "wia" ], extraArguments ? [ ] }: {
    inherit id label;
    description = "Wii and GameCube games";
    icon = "builtin:wii";
    type = "library";
    command = [ "${package}/bin/dolphin-emu" ] ++ extraArguments;
    library = {
      inherit directories extensions;
      arguments = [ "--batch" "--exec" "{file}" ];
    };
    players = 4;
    playersLabel = "Wii Remotes";
    saveStates = {
      slots = 6;
      save = [ "${pkgs.wtype}/bin/wtype" "-M" "shift" "-k" "F{slot}" "-m" "shift" ];
      load = [ "${pkgs.wtype}/bin/wtype" "-k" "F{slot}" ];
    };
    # Dolphin is X11-only: it runs under Xwayland, and its windows come and go.
    ready.window.any = true;
    exitWhen.windowClosed = false;
    timeouts = { start = 30; stop = 15; };
    # Suspended: frozen (no CPU), and it resumes on the exact frame.
    suspend = { whileSuspended = "freeze"; exclusive = "game"; };
  };
}
