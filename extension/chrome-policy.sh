#!/usr/bin/env bash
# Opt-in: add the web-app bridge to Google Chrome through Chrome's managed policy.
#
#   extension/chrome-policy.sh enable    # asks for your sudo password
#   extension/chrome-policy.sh disable   # asks for your sudo password
#   extension/chrome-policy.sh status    # 0 current, 3 not enabled, 4 out of date
#
# Google Chrome ignores --load-extension, so the flags-file auto-load that works in
# Chromium and Brave does nothing there. Chrome does install extensions an
# administrator lists in policy, which is how Omarchy adds its own extensions to
# Chrome. This script does the same for the bridge:
#   /usr/local/share/browser-better-default/chrome/{browser-picker-bridge.crx,updates.xml}
#   /etc/opt/chrome/policies/managed/browser-better-default.json
# All three are root-owned. The policy force-installs the signed CRX for every
# Chrome profile on this machine, and the bridge installer lets that extension ID
# talk to the native host. Nothing else in Browser Better Default uses root.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CRX="$REPO/extension/chrome/browser-picker-bridge.crx"
INFO="$REPO/extension/chrome/crx_info.py"
# The packed extension's update_url names this share dir, so Chrome keeps
# updating from it after the first install (scripts/pack-chrome-extension).
POLICY_DIR=/etc/opt/chrome/policies/managed
SHARE_DIR=/usr/local/share/browser-better-default/chrome

# Tests run rootless, and only they may point the script at temporary directories.
ROOTLESS="${BROWSER_PICKER_CHROME_ROOTLESS:-0}"
if [ "$ROOTLESS" = 1 ]; then
  POLICY_DIR="${BROWSER_PICKER_CHROME_POLICY_DIR:-$POLICY_DIR}"
  SHARE_DIR="${BROWSER_PICKER_CHROME_SHARE_DIR:-$SHARE_DIR}"
  AS_ROOT=()
  OWNER=()
elif [ "$(id -u)" = 0 ]; then
  AS_ROOT=()
  OWNER=(-o root -g root)
else
  AS_ROOT=(sudo)
  OWNER=(-o root -g root)
fi
POLICY="$POLICY_DIR/browser-better-default.json"
INSTALLED_CRX="$SHARE_DIR/browser-picker-bridge.crx"
UPDATES="$SHARE_DIR/updates.xml"

WORK=""
trap '[ -z "$WORK" ] || rm -rf "$WORK"' EXIT

as_root() {
  "${AS_ROOT[@]}" "$@"
}

# A symlink, or a directory another user owns or can write, anywhere on the
# path could redirect a root write or removal. Check every existing component.
check_path() {  # <dir>
  local path="" part mode
  local -a parts
  IFS=/ read -ra parts <<<"${1#/}"
  for part in "${parts[@]}"; do
    path="$path/$part"
    [ -e "$path" ] || [ -L "$path" ] || return 0
    if [ -L "$path" ] || [ ! -d "$path" ]; then
      echo "Refusing to write through $path: it is not a plain directory." >&2
      exit 1
    fi
    [ "$ROOTLESS" = 1 ] && continue
    mode="$(stat -c %a "$path")"
    if [ "$(stat -c %U "$path")" != root ] || (( 8#$mode & 8#022 )); then
      echo "Refusing to write into $path: only root may own and write it." >&2
      exit 1
    fi
  done
}

# Render the expected updates.xml and policy for the checkout's CRX into $WORK.
render() {
  local ext_id version
  read -r ext_id version < <(python3 "$INFO" "$CRX") || true
  if ! [[ "${ext_id:-}" =~ ^[a-p]{32}$ ]] || [ -z "${version:-}" ]; then
    echo "Could not read the extension ID from $CRX." >&2
    exit 1
  fi
  EXT_ID="$ext_id"
  VERSION="$version"
  WORK="$(mktemp -d)"

  python3 - "$ext_id" "$version" "$SHARE_DIR" "$WORK" <<'PY'
import json, os, sys
from pathlib import Path
from urllib.parse import quote
from xml.sax.saxutils import quoteattr

ext_id, version, share, work = sys.argv[1:]
base = "file://" + quote(os.path.abspath(share))
Path(work, "updates.xml").write_text(
    "<?xml version='1.0' encoding='UTF-8'?>\n"
    "<gupdate xmlns='http://www.google.com/update2/response' protocol='2.0'>\n"
    f"  <app appid={quoteattr(ext_id)}><updatecheck "
    f"codebase={quoteattr(base + '/browser-picker-bridge.crx')} "
    f"version={quoteattr(version)} /></app>\n"
    "</gupdate>\n"
)
# ExtensionInstallForcelist instead of ExtensionSettings: Chrome takes each
# policy from one file only, and Omarchy's omarchy-extensions.json already
# owns ExtensionSettings. Chrome combines the two policies.
Path(work, "policy.json").write_text(json.dumps(
    {"ExtensionInstallForcelist": [f"{ext_id};{base}/updates.xml"]}, indent=2) + "\n")
PY
}

status() {
  if [ ! -e "$POLICY" ] && [ ! -e "$INSTALLED_CRX" ] && [ ! -e "$UPDATES" ]; then
    echo "The Chrome bridge policy is not enabled."
    return 3
  fi
  render
  if ! cmp -s "$CRX" "$INSTALLED_CRX" || ! cmp -s "$WORK/updates.xml" "$UPDATES" ||
    ! cmp -s "$WORK/policy.json" "$POLICY"; then
    echo "The Chrome bridge policy is incomplete or older than this checkout."
    echo "Run extension/chrome-policy.sh enable to update it."
    return 4
  fi
  echo "The Chrome bridge policy is enabled and current."
}

enable() {
  render
  echo "Installing the Chrome bridge policy (extension $EXT_ID, version $VERSION)."
  [ "${#AS_ROOT[@]}" = 0 ] || echo "This step writes root-owned files, so sudo asks for your password."
  check_path "$SHARE_DIR"
  check_path "$POLICY_DIR"
  # install -d would also reset the mode of a directory that already exists.
  [ -d "$SHARE_DIR" ] || as_root install -d -m 0755 "${OWNER[@]}" "$SHARE_DIR"
  [ -d "$POLICY_DIR" ] || as_root install -d -m 0755 "${OWNER[@]}" "$POLICY_DIR"
  as_root install -m 0644 "${OWNER[@]}" -T "$CRX" "$INSTALLED_CRX"
  as_root install -m 0644 "${OWNER[@]}" -T "$WORK/updates.xml" "$UPDATES"
  as_root install -m 0644 "${OWNER[@]}" -T "$WORK/policy.json" "$POLICY"
  echo "  $POLICY"
  echo "  $INSTALLED_CRX"
  echo "Restart Google Chrome and its web apps. chrome://policy should list"
  echo "ExtensionInstallForcelist, and chrome://extensions the bridge as installed by policy."
}

disable() {
  if [ ! -e "$POLICY" ] && [ ! -e "$SHARE_DIR" ]; then
    echo "The Chrome bridge policy is not enabled."
    return 0
  fi
  [ "${#AS_ROOT[@]}" = 0 ] || echo "Removing root-owned files, so sudo asks for your password."
  check_path "$POLICY_DIR"
  check_path "$SHARE_DIR"
  as_root rm -f "$POLICY" "$INSTALLED_CRX" "$UPDATES"
  if [ -d "$SHARE_DIR" ]; then
    as_root rmdir "$SHARE_DIR" 2>/dev/null || true
    as_root rmdir "$(dirname "$SHARE_DIR")" 2>/dev/null || true
  fi
  echo "Removed the Chrome bridge policy. Restart Google Chrome to drop the extension."
}

case "${1:-}" in
  enable) enable ;;
  disable) disable ;;
  status) status ;;
  *)
    echo "Usage: extension/chrome-policy.sh enable|disable|status" >&2
    exit 2
    ;;
esac
