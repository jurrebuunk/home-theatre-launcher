# Flatwork TV cursors

Round, bold XCursor theme for the Flatwork TV launcher (labwc + Qt/QML on Wayland).
Theme name: **FlatworkTV**.

## Contents

| Path | What |
| --- | --- |
| `generate.py` | Writes every source SVG into `src/`. Edit colours/sizes here, then re-run. Python 3, no deps. |
| `src/*.svg` | 64×64 sources: 5 static cursors + 24 frames each for `wait` and `progress`. Already generated. |
| `build.sh` | Renders PNGs (`rsvg-convert`) and packs them with `xcursorgen` into `FlatworkTV/`. |
| `default.nix` | Nix derivation that runs `build.sh` and installs to `$out/share/icons/FlatworkTV`. |
| `preview/` | `preview.png` sheet and animated SVG previews of the spinners. Not used by the build. |

## Cursors

All cursors click from their **centre** (hotspot = size / 2).

| File | Shape | When | Aliases installed |
| --- | --- | --- | --- |
| `default` | white ball, r 18 | resting | `left_ptr`, `arrow`, `top_left_arrow`, `context-menu`, `help`, `alias`, `copy`, `cell`, `crosshair`, `move`, `all-scroll` |
| `pointer` | bigger white ball, r 25 | over anything clickable | `hand1`, `hand2`, `pointing_hand`, `grab`, `openhand` + legacy hashes |
| `pressed` | small white ball, r 12 | while the button is held | `grabbing`, `closedhand`, `dnd-move` |
| `wait` | accent spinner bar, animated | busy, input blocked | `watch` |
| `progress` | small white ball + spinner bar, animated | busy, still clickable | `left_ptr_watch`, `half-busy` + legacy hashes |
| `text` | rounded capsule | over a text field | `xterm`, `ibeam`, `vertical-text` |
| `not-allowed` | red ball with slash | over something disabled | `crossed_circle`, `forbidden`, `no-drop`, `dnd-no-drop`, `circle` |

Resize cursors (`*-resize`, `col-resize`, …) are not drawn; they fall back to Adwaita via `Inherits=Adwaita`.
The launcher has no window resizing, so this should never show.

Colours come from the Flatwork TV tokens: outline `#1b1818`, fill `#ece9e9`, spinner `#8aa1a8`, danger `#c97070`.

## Animation

`wait` and `progress` have 24 frames, rotated 15° apart, 42 ms each (one turn per second).
Override with `FRAMES` (must match `generate.py`) and `DELAY` (ms) when running `build.sh`.

## Sizes

`build.sh` embeds 32, 48, 64, 96 and 128 px (override with `SIZES="…"`).
Recommended for a 1080p TV at couch distance: **`XCURSOR_SIZE=64`**. Use 96 for 4K or a far couch.

## NixOS integration

```nix
{ pkgs, ... }:
let flatworkCursors = pkgs.callPackage ./flatwork-tv-cursors { };
in {
  environment.systemPackages = [ flatworkCursors ];

  # Session environment for labwc and the Qt launcher.
  environment.sessionVariables = {
    XCURSOR_THEME = "FlatworkTV";
    XCURSOR_SIZE = "64";
  };
}
```

For labwc, also put the same two variables in the session user's
`~/.config/labwc/environment` (or the module-generated equivalent), so the compositor and
every client started from it agree:

```
XCURSOR_THEME=FlatworkTV
XCURSOR_SIZE=64
```

Expose both as typed options in `services.home-theatre-launcher.appearance.cursor`
(`theme`, `size`), defaulting to this package and 64.

## Using `pressed` from the launcher

`pressed` is not a state the compositor switches to on its own. In the QML UI, set it while a
pointer button is held (for example with `HoverHandler { cursorShape: … }` switching to a
`QCursor` loaded from the theme, or by setting `Qt.ClosedHandCursor`, which maps to
`closedhand`/`grabbing` → `pressed` through the aliases above).
Clickable items should use `Qt.PointingHandCursor` → `pointer`.

## Build by hand

```sh
python3 generate.py          # only if you changed generate.py
./build.sh ./out             # needs rsvg-convert and xcursorgen
ls out/FlatworkTV/cursors
```
