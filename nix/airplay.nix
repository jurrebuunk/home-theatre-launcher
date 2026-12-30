# AirPlay receiver for the launcher: UxPlay, patched to print one machine-
# readable "@htl <event>" line per event (connect, PIN, music / mirroring,
# progress), and htl-airplay (airplay/htl-airplay.py), which turns those into
# the launcher's state file and an MPRIS player.
{ lib, uxplay, python3Packages, writers, systemd, avahi }:

let
  receiver = uxplay.overrideAttrs (old: {
    pname = "uxplay-htl";
    patches = (old.patches or [ ]) ++ [ ./airplay/uxplay-events.patch ];
  });
  helper = writers.writePython3Bin "htl-airplay" {
    libraries = [ python3Packages.dbus-next ];
    flakeIgnore = [ "E501" "E731" "F722" "F821" ];
  } (builtins.readFile ../airplay/htl-airplay.py);
in
{
  uxplay = receiver;
  inherit helper;
  # Tools the helper calls, by absolute path.
  environment = {
    HTL_SYSTEMCTL = "${systemd}/bin/systemctl";
    HTL_AVAHI_BROWSE = "${avahi}/bin/avahi-browse";
  };
}
