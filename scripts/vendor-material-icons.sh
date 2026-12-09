#!/usr/bin/env bash
# Copies the Material Symbols (Rounded, weight 300) used by the launcher into
# launcher/assets. Internal names stay stable; only this table maps them.
# Usage: scripts/vendor-material-icons.sh [version]
set -euo pipefail
version="${1:-0.48.3}"
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL "https://registry.npmjs.org/@material-symbols/svg-300/-/svg-300-${version}.tgz" | tar xz -C "$tmp"
src="$tmp/package/rounded"

declare -A ui=(
  [bluetooth]=bluetooth [bluetooth-off]=bluetooth_disabled
  [ethernet]=lan [ethernet-off]=signal_disconnected
  [power]=power_settings_new [search]=search
  [chevron-left]=chevron_left [chevron-right]=chevron_right [chevron-small]=chevron_right
  [link]=link [shield-check]=verified_user [trash]=delete
  [check]=check [x]=close [refresh]=refresh
  [warning-triangle]=warning [error-square]=error
  [gamepad]=sports_esports [remote]=settings_remote [headphones]=headphones
  [keyboard]=keyboard [speaker]=soundbar [mouse]=mouse [phone]=mobile_2
  [device]=devices_other [home]=home [arrows]=open_with
  [wifi]=wifi [wifi-2]=wifi_2_bar [wifi-1]=wifi_1_bar [wifi-off]=wifi_off
  [lock]=lock [eye]=visibility [eye-off]=visibility_off [plus]=add
  [backspace]=backspace [shift]=shift [space]=space_bar [globe]=language
  [play]=play_arrow [clock]=schedule
  [volume]=volume_up [volume-off]=volume_off [minus]=remove [arrow-right]=arrow_forward
  [arrow-down]=arrow_downward [link-off]=link_off [tv]=tv
  [battery-high]=battery_horiz_075 [battery-mid]=battery_horiz_050 [battery-low]=battery_horiz_000
  [star]=star [star-filled]=star-fill [moon]=bedtime [stop]=stop [monitor]=desktop_windows
  [chevron-down]=keyboard_arrow_down
  [save]=save [history]=history [stats]=bar_chart [swap]=swap_horiz [rumble]=mobile_vibrate
  [sync]=sync [hosts]=dns [players]=group [wii-remote]=settings_remote [logout]=logout
  [checklist]=checklist [schedule]=schedule [sound]=volume_up
)
declare -A apps=(
  [stream]=smart_display [tv]=tv [android]=android [gamepad]=stadia_controller
  [wii]=settings_remote [android-tv]=live_tv
  [desktop]=desktop_windows [cast]=cast [music]=music_note [movie]=movie [web]=public
)

rm -f "$root"/launcher/assets/icons/*.svg "$root"/launcher/assets/apps/*.svg
for name in "${!ui[@]}"; do cp "$src/${ui[$name]}.svg" "$root/launcher/assets/icons/$name.svg"; done
for name in "${!apps[@]}"; do cp "$src/${apps[$name]}.svg" "$root/launcher/assets/apps/$name.svg"; done
cp "$tmp/package/LICENSE" "$root/launcher/assets/LICENSE-material-symbols.txt"
echo "Material Symbols ${version}: ${#ui[@]} UI icons, ${#apps[@]} app icons"
