#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" XDG_CONFIG_HOME="$tmp/.config" XDG_DATA_HOME="$tmp/.local/share"
unset WAYLAND_DISPLAY

xdg-settings() { :; }
omarchy-theme-set-icons() { :; }
omarchy-cmd-default-browser() { echo "$BROWSER_TARGET"; }
xdg-mime() {
  case "$1" in
    default) return 0 ;;
    query)
      case "$3" in
        x-scheme-handler/mailto) echo "$MAIL_HANDLER" ;;
        *) echo "$WEB_HANDLER" ;;
      esac ;;
  esac
}
export -f xdg-settings omarchy-theme-set-icons omarchy-cmd-default-browser xdg-mime
export WEB_HANDLER=omarchy-browser.desktop MAIL_HANDLER=browser-picker.desktop BROWSER_TARGET=browser-picker.desktop

install_picker() {
  bash "$root/install.sh" --no-bridge >/dev/null
}

expect_failure() {
  if install_picker 2>"$tmp/error"; then
    echo "Unexpected success for $1" >&2
    exit 1
  fi
  grep -Fq "Could not set Browser Picker as the default for x-scheme-handler/$1." "$tmp/error"
}

install_picker
BROWSER_TARGET=firefox.desktop expect_failure http
MAIL_HANDLER=omarchy-browser.desktop expect_failure mailto
WEB_HANDLER=firefox.desktop expect_failure http
WEB_HANDLER=browser-picker.desktop BROWSER_TARGET=firefox.desktop install_picker
