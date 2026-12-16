#!/usr/bin/env bash
# Build the Flatwork TV XCursor theme from ./src.
#   ./build.sh [out-dir]      -> <out-dir>/FlatworkTV/{index.theme,cursors/*}
# Needs: rsvg-convert (librsvg) and xcursorgen (xorg.xcursorgen).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$HERE/build}"
SIZES="${SIZES:-32 48 64 96 128}"   # nominal cursor sizes to embed
DELAY="${DELAY:-42}"                # ms per animation frame (24 frames ≈ 1 s per turn)
FRAMES="${FRAMES:-24}"

THEME="$OUT/FlatworkTV"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
rm -rf "$THEME"
mkdir -p "$THEME/cursors"

for tool in rsvg-convert xcursorgen; do
  command -v "$tool" >/dev/null || { echo "missing: $tool" >&2; exit 1; }
done

png() {  # <svg-name> <size> -> path
  local out="$WORK/$1-$2.png"
  [ -f "$out" ] || rsvg-convert -w "$2" -h "$2" "$HERE/src/$1.svg" -o "$out"
  echo "$out"
}

# Static cursors: every one clicks from its centre.
for name in default pointer pressed text not-allowed; do
  cfg="$WORK/$name.cfg"; : > "$cfg"
  for s in $SIZES; do
    echo "$s $((s / 2)) $((s / 2)) $(png "$name" "$s")" >> "$cfg"
  done
  xcursorgen "$cfg" "$THEME/cursors/$name"
done

# Animated cursors: spinner bar, one frame list per size.
for name in wait progress; do
  cfg="$WORK/$name.cfg"; : > "$cfg"
  for s in $SIZES; do
    for i in $(seq -f "%02g" 0 $((FRAMES - 1))); do
      echo "$s $((s / 2)) $((s / 2)) $(png "$name-$i" "$s") $DELAY" >> "$cfg"
    done
  done
  xcursorgen "$cfg" "$THEME/cursors/$name"
done

# Aliases: X11 names, CSS / cursor-shape-v1 names and common legacy hashes.
alias_to() {  # <target> <alias...>
  local target="$1"; shift
  for a in "$@"; do ln -sf "$target" "$THEME/cursors/$a"; done
}
alias_to default     left_ptr arrow top_left_arrow context-menu help alias copy cell crosshair move all-scroll
alias_to pointer     hand1 hand2 pointing_hand grab openhand \
                     e29285e634086352946a0e7090d73106 9d800788f1b08800ae810202380a0822
alias_to pressed     grabbing closedhand dnd-move
alias_to text        xterm ibeam vertical-text
alias_to wait        watch
alias_to progress    left_ptr_watch half-busy \
                     00000000000000020006000e7e9ffc3f 08e8e1c95fe2fc01f976f1e063a24ccd \
                     3ecb610c1bf2410f44200f48c40d3599
alias_to not-allowed crossed_circle forbidden no-drop dnd-no-drop circle \
                     03b6e0fcb3499374a867c041f52298f0

cat > "$THEME/index.theme" <<THEME_EOF
[Icon Theme]
Name=Flatwork TV
Comment=Round, bold cursors for the Flatwork TV launcher
Inherits=Adwaita
THEME_EOF

echo "built $THEME"
