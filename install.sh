#!/usr/bin/env bash
# Install browser-picker: symlink the executables, register the .desktop files,
# seed config from the examples, and set the picker as the default link handler.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HOME/.local/bin"
APPS="$HOME/.local/share/applications"
CFG="${XDG_CONFIG_HOME:-$HOME/.config}/browser-picker"
INSTALL_BRIDGE="${BROWSER_PICKER_INSTALL_BRIDGE:-0}"
SET_DEFAULT=1

usage() {
  cat <<'EOF'
Usage: ./install.sh [--with-bridge|--no-bridge] [--refresh]

Installs the core browser-picker link handler by default.

Options:
  --with-bridge   Also install the Chromium/omarchy web-app bridge.
                  This edits user-level Chromium flags files and installs a
                  native-messaging host; see docs/BRIDGE.md.
  --no-bridge     Core install only (default).
  --refresh       Refresh the launchers and symlinks without changing link defaults.
  -h, --help      Show this help.

Environment:
  BROWSER_PICKER_INSTALL_BRIDGE=1  Same as --with-bridge.
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --with-bridge|--install-bridge)
      INSTALL_BRIDGE=1 ;;
    --no-bridge|--without-bridge)
      INSTALL_BRIDGE=0 ;;
    --refresh)
      SET_DEFAULT=0 ;;
    -h|--help)
      usage
      exit 0 ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2 ;;
  esac
  shift
done

case "$INSTALL_BRIDGE" in
  1|true|TRUE|yes|YES|on|ON) INSTALL_BRIDGE=1 ;;
  0|false|FALSE|no|NO|off|OFF|"") INSTALL_BRIDGE=0 ;;
  *)
    echo "Invalid BROWSER_PICKER_INSTALL_BRIDGE value: $INSTALL_BRIDGE" >&2
    exit 2 ;;
esac

mkdir -p "$BIN" "$APPS" "$CFG"
setup_pending="$CFG/first-install-pending"
if [ "$SET_DEFAULT" = "1" ] && [ ! -e "$CFG/browsers.conf" ] && [ ! -e "$CFG/rules.conf" ]; then
  touch "$setup_pending"
fi

# Executables: symlinked so edits in the repo go live immediately.
ln -sf "$REPO/bin/browser-picker"             "$BIN/browser-picker"
ln -sf "$REPO/bin/browser-picker-apps"        "$BIN/browser-picker-apps"
ln -sf "$REPO/bin/browser-picker-rules"    "$BIN/browser-picker-rules"
ln -sf "$REPO/bin/browser-picker-recommend"   "$BIN/browser-picker-recommend"
ln -sf "$REPO/bin/browser-picker-profiles"    "$BIN/browser-picker-profiles"
ln -sf "$REPO/bin/browser-picker-menu-select" "$BIN/browser-picker-menu-select"
ln -sf "$REPO/bin/browser-picker-bridge-status" "$BIN/browser-picker-bridge-status"

# Desktop entries: expand @BINDIR@ to the absolute bin path (xdg needs an abs Exec).
for d in browser-picker browser-picker-rules; do
  sed "s|@BINDIR@|$BIN|g" "$REPO/applications/$d.desktop" > "$APPS/$d.desktop"
done
update-desktop-database "$APPS" 2>/dev/null || true

# Icon. A fixed PNG sits in hicolor's 192x192 dir, which no usual icon size
# matches exactly, and launchers prefer an SVG of the same name, so it only
# shows when nothing better is there. Omarchy's
# icon sets are keyed by Icon= name: the templates under icons/<set>/ go into
# the user's layer of each set, and Omarchy draws the current one in the
# theme's colors and links it into hicolor's scalable dir, which wins.
ICON_NAME=browser-better-default
ICON_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/192x192/apps"
mkdir -p "$ICON_DIR"
ln -sf "$REPO/icons/$ICON_NAME.png" "$ICON_DIR/$ICON_NAME.png"
if command -v omarchy-theme-set-icons >/dev/null 2>&1; then
  # omarchy-theme-set-icons reads $HOME/.config, whatever XDG_CONFIG_HOME says.
  OMARCHY_ICON_SETS="$HOME/.config/omarchy/icons"
  for template in "$REPO"/icons/*/"$ICON_NAME.svg.tpl"; do
    set_dir="$OMARCHY_ICON_SETS/$(basename "$(dirname "$template")")"
    mkdir -p "$set_dir"
    ln -sf "$template" "$set_dir/$ICON_NAME.svg.tpl"
  done
  omarchy-theme-set-icons >/dev/null 2>&1 || true
fi

# An installed web-app bridge keeps loading after the extension moved to
# extension/chromium/, so Refresh launchers repairs it too.
"$REPO/extension/install-bridge.sh" --migrate-only ||
  echo "Could not update the web-app bridge path in a browser flags file; rerun the bridge installer." >&2
# Updating the checkout does not touch the root-owned copy Chrome installs from.
chrome_policy=0
"$REPO/extension/chrome-policy.sh" status >/dev/null 2>&1 || chrome_policy=$?
if [ "$chrome_policy" = 4 ]; then
  echo "The Google Chrome bridge is out of date; run $REPO/extension/chrome-policy.sh enable (uses sudo)." >&2
fi

# Seed config from examples without clobbering an existing setup.
[ -f "$CFG/browsers.conf" ] || cp "$REPO/config/browsers.conf.example" "$CFG/browsers.conf"
[ -f "$CFG/rules.conf" ]    || cp "$REPO/config/rules.conf.example"    "$CFG/rules.conf"
[ -f "$CFG/apps.conf" ]     || cp "$REPO/config/apps.conf.example"     "$CFG/apps.conf"

# Make the picker the default for links on request.
if [ "$SET_DEFAULT" = "1" ]; then
  if command -v xdg-settings >/dev/null 2>&1; then
    xdg-settings set default-web-browser browser-picker.desktop 2>/dev/null || true
  fi
  link_types=(x-scheme-handler/http x-scheme-handler/https x-scheme-handler/mailto)
  xdg-mime default browser-picker.desktop "${link_types[@]}"
  for link_type in "${link_types[@]}"; do
    handler=$(xdg-mime query default "$link_type") || handler=""
    # Hyprland can route both web schemes through Omarchy's browser launcher.
    if [[ $handler == omarchy-browser.desktop && $link_type == x-scheme-handler/http?(s) ]]; then
      handler=$(omarchy-cmd-default-browser 2>/dev/null) || handler=""
    fi
    if [ "$handler" != browser-picker.desktop ]; then
      echo "Could not set Browser Picker as the default for $link_type." >&2
      exit 1
    fi
  done
fi

cat <<EOF
Installed browser-picker.
  • Manage rules:   browser-picker-rules   (or "Browser Better Default" in your launcher)
  • Detect profiles: open the rules editor and rescan profiles
  • Config lives in: $CFG
Click any link to see the picker. Omarchy uses its native menu.
EOF

if [ "$INSTALL_BRIDGE" = "1" ]; then
  echo
  echo "Installing optional Chromium/omarchy web-app bridge (--with-bridge)..."
  "$REPO/extension/install-bridge.sh"
else
  bridge_rc=0
  bridge_summary="$(python3 "$REPO/bin/browser-picker-bridge-status" --check 2>/dev/null)" || bridge_rc=$?
  echo
  if [ "$bridge_rc" = "0" ]; then
    echo "$bridge_summary"
  elif [ "$bridge_rc" = "1" ]; then
    echo "$bridge_summary"
    echo "To repair or finish bridge setup, rerun ./install.sh --with-bridge or fully quit and reopen affected browsers."
  else
    cat <<EOF
Optional: Chromium/omarchy web-app windows bypass the normal system link handler. To route
links opened from those app windows through browser-picker too, run:
  ./install.sh --with-bridge
See docs/BRIDGE.md first; it installs a native-messaging host and edits browser flags files.
EOF
  fi
fi

if [ -f "$setup_pending" ] && [ "$SET_DEFAULT" = "1" ]; then
  rm -f "$setup_pending"
  if [ -t 1 ] && [ -n "${WAYLAND_DISPLAY:-}" ] && command -v omarchy-shell >/dev/null 2>&1; then
    omarchy-shell shell summon browser-better-default '{"setup":true}' >/dev/null 2>&1 || true
  fi
fi
