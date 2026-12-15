#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# A backup Escape key for when the Touch Bar is dark (after waking from suspend):
# Alt + the key left of 1 (` on US layouts, keycode 49) sends Escape.
# Adds a marked block to ~/.config/hypr/bindings.lua; run as your user, not root.
#
#   scripts/macbook-esc-key.sh install
#   scripts/macbook-esc-key.sh remove
set -euo pipefail
[ "$(id -u)" != 0 ] || { echo "run as your user, without sudo" >&2; exit 1; }
F="$HOME/.config/hypr/bindings.lua"
BEGIN="-- >>> macbook-esc-key (omarchy-macbookpro13-3)"
END="-- <<< macbook-esc-key"

strip() { [ -f "$F" ] && sed -i "/^$BEGIN\$/,/^$END\$/d" "$F"; return 0; }

case "${1:-}" in
  install)
    [ -f "$F" ] || { echo "$F not found (is this Omarchy?)" >&2; exit 1; }
    cp "$F" "$F.bak.$(date +%s)"
    strip
    cat >> "$F" <<EOF
$BEGIN
-- Backup Escape while the Touch Bar is dark: Alt + the key left of 1.
-- Down/up split as in Omarchy's clipboard.lua (send_shortcut can leave keys stuck).
o.bind("ALT + code:49", "Escape (backup for the Touch Bar)", function()
  hl.dispatch(hl.dsp.send_key_state({ mods = "", key = "Escape", state = "down" }))
  hl.timer(function()
    hl.dispatch(hl.dsp.send_key_state({ mods = "", key = "Escape", state = "up" }))
  end, { timeout = 50, type = "oneshot" })
end)
$END
EOF
    ;;
  remove) strip ;;
  *) sed -n "2,/^set -euo/{/^set -euo/!p}" "$0"; exit 1 ;;
esac
if command -v hyprctl >/dev/null && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
  hyprctl reload >/dev/null
  errs=$(hyprctl configerrors)
  if [ -n "$errs" ] && ! grep -qi 'no errors' <<<"$errs"; then echo "Hyprland config errors:"; echo "$errs"; exit 1; fi
fi
echo "done ($1)"
