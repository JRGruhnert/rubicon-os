#!/usr/bin/env bash
# SVG -> branding assets: coloured ASCII, icon sizes, watermark.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for f in /rubicon.env "$HERE/../../rubicon.env"; do
    [ -r "$f" ] && . "$f" && break
done
OUT=$(realpath -m "${OUT:-$HERE/../../output}")
SVG=$(realpath -m "${SVG:-$HERE/logo.svg}")
BRAND=$OUT/usr/share/rubicon/branding
ICONS=$OUT/usr/share/icons/hicolor
PIXMAPS=$OUT/usr/share/pixmaps
LABEL=${LABEL:-${NAME:-RUBICON}}
SIZES=${SIZES:-16 22 24 32 36 48 96 256}
ASCII_COLS=${ASCII_COLS:-40}
ASCII_CELL_ASPECT=${ASCII_CELL_ASPECT:-2}
ASCII_ROWS=${ASCII_ROWS:-$(( ASCII_COLS / ASCII_CELL_ASPECT ))}
WATERMARK_WIDTH=${WATERMARK_WIDTH:-480}

command -v magick >/dev/null || { echo "error: ImageMagick (magick) required" >&2; exit 1; }
python3 -c 'import PIL' >/dev/null 2>&1 || { echo "error: python3 Pillow required" >&2; exit 1; }
[ -f "$SVG" ] || { echo "error: source SVG not found: $SVG" >&2; exit 1; }

mkdir -p "$BRAND"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

magick -background none -density 384 "$SVG" -resize 1024x1024 PNG32:"$WORK/master.png"

for n in $SIZES; do
    mkdir -p "$ICONS/${n}x${n}/apps"
    magick "$WORK/master.png" -filter Lanczos -resize "${n}x${n}" -strip \
        PNG32:"$ICONS/${n}x${n}/apps/rubicon-logo.png"
done

mkdir -p "$PIXMAPS"
magick "$WORK/master.png" -filter Lanczos -resize 512x512 -strip PNG32:"$PIXMAPS/rubicon-logo.png"
magick "$WORK/master.png" -filter Lanczos -resize 512x512 -strip PNG32:"$BRAND/logo.png"

magick "$WORK/master.png" -filter Lanczos -resize 128x128 -strip PNG32:"$WORK/mark.png"
magick -background none -font "$(fc-match -f '%{file}' 'DejaVu Sans:bold')" -pointsize 110 \
    -fill '#F4F4F5' label:"$LABEL" -strip PNG32:"$WORK/word.png"
magick "$WORK/mark.png" \( "$WORK/word.png" -gravity center \) -background none -bordercolor none \
    -gravity west -splice 18x0 +append -border 10 -strip PNG32:"$WORK/wordmark.png"
magick "$WORK/wordmark.png" -filter Lanczos -resize "${WATERMARK_WIDTH}x" -strip \
    PNG32:"$BRAND/watermark.png"

mkdir -p "$OUT/usr/share/backgrounds/rubicon"
magick -size 3840x2160 gradient:'#0b0b0f-#1a1a24' \
    \( "$WORK/master.png" -filter Lanczos -resize 900x900 \) \
    -gravity center -composite -strip PNG24:"$OUT/usr/share/backgrounds/rubicon/wallpaper.png"

python3 - "$WORK/master.png" "$BRAND/ascii.txt" "$ASCII_COLS" "$ASCII_ROWS" <<'PY'
import sys
from PIL import Image

# Half-block rendering: one character cell carries two vertical pixels via the
# upper-half block (▀), with a foreground and a background colour. Compared to a
# luminance ramp this keeps the image's own colours (nothing averages into the dark
# backdrop), doubles the vertical resolution, and lets a dark logo stay visible on a
# dark terminal. A character cell is roughly twice as tall as wide, so "rows" cells
# cover 2*rows pixels and a square image needs rows = cols/2.
src, dst, cols, rows = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])

im = Image.open(src).convert("RGBA")
px = im.resize((cols, rows * 2), Image.BOX).load()

lines = []
for y in range(rows):
    out = []
    for x in range(cols):
        top, bottom = px[x, 2 * y], px[x, 2 * y + 1]
        t_on, b_on = top[3] > 32, bottom[3] > 32
        if not t_on and not b_on:
            out.append(" ")
        elif t_on and b_on:
            out.append(
                f"\x1b[38;2;{top[0]};{top[1]};{top[2]};"
                f"48;2;{bottom[0]};{bottom[1]};{bottom[2]}m\u2580"
            )
        elif t_on:
            out.append(f"\x1b[38;2;{top[0]};{top[1]};{top[2]}m\u2580")
        else:
            out.append(f"\x1b[48;2;{bottom[0]};{bottom[1]};{bottom[2]}m\u2584")
    line = "".join(out).rstrip()
    lines.append(f"{line}\x1b[0m" if line.strip() else "")

while lines and not lines[0]:
    lines.pop(0)
while lines and not lines[-1]:
    lines.pop()

with open(dst, "w") as fh:
    fh.write("\n".join(lines) + "\n")
print(f"ascii {cols}x{len(lines)} cells ({cols}x{2 * len(lines)} px) truecolor -> {dst}")
PY

grep -q '/usr/share/rubicon/branding/ascii.txt' "$HERE/config.jsonc" || {
    echo "error: $HERE/config.jsonc must point its logo at /usr/share/rubicon/branding/ascii.txt" >&2
    exit 1
}

install -Dm644 "$HERE/config.jsonc" "$OUT/etc/fastfetch/config.jsonc"
install -Dm644 "$HERE/rubicon-fetch.sh" "$OUT/etc/profile.d/rubicon-fetch.sh"

echo "prebuilt assets -> $OUT"
