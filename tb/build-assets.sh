#!/bin/bash
# Render the Touch Bar carousel assets (runs as the normal user).
#   esc.png / esc-pressed.png  fixed ESC button (ESC_W x 60)
#   slide-*.png                carousel slides (VIEW_W x 60)
#   strip.png                  slides side by side + first slide again (seamless loop)
#   preview.png                one full 2170x60 frame, for checking the look
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/assets-src"
OUT="${1:-$HERE/assets}"
mkdir -p "$OUT"
cd "$OUT"

W=2170; H=60; ESC_W=176; GAP=14; VIEW_W=$((W - ESC_W - GAP))
BOLD=$(fc-match -f '%{file}' 'JetBrainsMono Nerd Font:bold')
REG=$(fc-match -f '%{file}' 'JetBrainsMono Nerd Font')
BG='#0a0118'

# ---- ESC button: rounded key, like the macOS one
key() { # $1 out, $2 fill, $3 text colour
  magick -size ${ESC_W}x$H xc:black \
    -fill "$2" -draw "roundrectangle 2,3 $((ESC_W - 3)),$((H - 4)) 12,12" \
    -font "$BOLD" -pointsize 26 -fill "$3" -gravity center -annotate +0+0 'esc' \
    "$1"
}
key esc.png '#2c2c34' '#f2f2f2'
key esc-pressed.png '#6366F1' '#ffffff'

# ---- logos
# Omarchy wordmark is black-on-transparent: recolour to white
sed 's/fill="#000"/fill="#ffffff"/' "$SRC/omarchy-logo.svg" > omarchy-white.svg
rsvg-convert -h 34 omarchy-white.svg -o omarchy-word.png
# FPA-Labs: drop the blinking-cursor animation and the subtitle line, trim, size to 46px
sed -e 's#<animate[^>]*/>##' -e 's#<text x="85" y="150"[^<]*</text>##' "$SRC/style-02-cursor.svg" > fpa.svg
rsvg-convert -h 400 fpa.svg -o fpa-big.png
magick fpa-big.png -trim +repage -resize x44 fpa-word.png
rsvg-convert -h 46 "$SRC/favicon.svg" -o fpa-icon.png
magick "$SRC/omarchy-icon.png" -resize 46x46 omarchy-icon.png

slide_base() { # $1 out, $2 accent-left, $3 accent-right
  magick -size ${VIEW_W}x$H "xc:$BG" \
    \( -size ${VIEW_W}x2 "gradient:$2-$3" \) -geometry +0+$((H - 2)) -composite "$1"
}

# 1. Omarchy wordmark, centred
slide_base s1.png '#0a0118' '#ffffff'
magick s1.png omarchy-word.png -gravity center -composite slide-1.png

# 2. FPA-Labs logo + url
slide_base s2.png '#6366F1' '#22D3EE'
magick s2.png \( fpa-word.png \) -gravity center -geometry -170+0 -composite \
  -font "$REG" -pointsize 24 -fill '#94A3B8' -gravity center -annotate +300+2 'fpa-labs.com' slide-2.png

# 3. Omarchy icon + tagline
slide_base s3.png '#22D3EE' '#A855F7'
magick s3.png omarchy-icon.png -gravity center -geometry -330+0 -composite \
  -font "$BOLD" -pointsize 26 -fill '#ffffff' -gravity center -annotate +40+0 'T1 Touch Bar  //  alive on Omarchy' slide-3.png

# 4. FPA-Labs icon + what they do
slide_base s4.png '#A855F7' '#D946EF'
magick s4.png fpa-icon.png -gravity center -geometry -390+0 -composite \
  -font "$REG" -pointsize 24 -fill '#E9D5FF' -gravity center -annotate +40+0 'AI  /  Digital Transformation  /  Consulting' slide-4.png

rm -f s1.png s2.png s3.png s4.png fpa-big.png
magick slide-1.png slide-2.png slide-3.png slide-4.png slide-1.png +append strip.png

# preview: one full frame (ESC + gap + first two slides half-way through a transition)
magick strip.png -crop ${VIEW_W}x$H+$((VIEW_W / 2))+0 +repage view.png
magick -size ${W}x$H xc:black esc.png -geometry +0+0 -composite \
  view.png -geometry +$((ESC_W + GAP))+0 -composite preview.png
rm -f view.png
echo "VIEW_W=$VIEW_W ESC_W=$ESC_W GAP=$GAP"
ls "$OUT"
