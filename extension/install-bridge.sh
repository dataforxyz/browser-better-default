#!/usr/bin/env bash
# Install the Browser Picker bridge: the native-messaging host + its manifest, plus
# auto-load of the extension via the browser flags file, so links opened from Chromium
# web-app (--app=) windows route through browser-picker.
#
# Auto-load works the omarchy way: Arch/omarchy Chromium wrappers read
# ~/.config/<browser>-flags.conf and apply those flags to every launch (all profiles and
# --user-data-dir web apps), so adding the extension to --load-extension there installs it
# everywhere with no manual "Load unpacked". A manual fallback is printed at the end.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXTDIR="$REPO/extension/chromium"
# The unpacked extension used to sit directly in extension/. It moved down a
# level so the Omarchy plugin marketplace sees a single top-level manifest.json.
OLD_EXTDIR="$REPO/extension"
BIN="$HOME/.local/bin"
HOST_NAME="com.dataforxyz.browser_picker"

# Repoint browser flags files that still load the old extension dir. Only that
# exact --load-extension entry changes; the pinned key keeps the extension ID.
migrate_load_extension() {
  local conf
  for conf in "$HOME"/.config/*-flags.conf; do
    [ -f "$conf" ] || continue
    python3 - "$conf" "$OLD_EXTDIR" "$EXTDIR" <<'PY'
import os, re, shutil, sys, tempfile
path, old, new = sys.argv[1:]
with open(path) as f:
    text = f.read()
def repoint(match):
    entries = match.group(2).split(",")
    if old not in entries:
        return match.group(0)
    kept = []
    for entry in entries:
        entry = new if entry == old else entry
        if entry != new or new not in kept:
            kept.append(entry)
    return match.group(1) + "--load-extension=" + ",".join(kept)
flag = re.compile(r"(^|\s)--load-extension=(\S+)")
updated = "".join(
    line if line.lstrip().startswith("#") else flag.sub(repoint, line)
    for line in text.splitlines(keepends=True)
)
if updated != text:
    # Swap in a complete copy beside the real file (through any symlink), so an
    # interrupted write never leaves the browser's flags half-written.
    real = os.path.realpath(path)
    # Respect a read-only flags file: fail as a direct write would.
    with open(real, "r+"):
        pass
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(real), prefix=".browser-picker-flags.")
    try:
        with os.fdopen(fd, "w") as f:
            f.write(updated)
        shutil.copymode(real, tmp)
        os.replace(tmp, real)
    except BaseException:
        os.unlink(tmp)
        raise
    print(f"  moved the bridge extension path in {path}")
PY
  done
}

if [ "${1:-}" = "--migrate-only" ]; then
  migrate_load_extension
  exit 0
fi

mkdir -p "$BIN"
ln -sf "$REPO/bin/browser-picker-host" "$BIN/browser-picker-host"

# Derive the extension ID from the public key pinned in manifest.json, so allowed_origins
# matches the ID Chromium will assign — same algorithm Chromium uses (sha256 -> a..p).
EXT_ID="$(python3 - "$EXTDIR/manifest.json" <<'PY'
import base64, hashlib, json, sys
key = json.load(open(sys.argv[1]))["key"]
der = base64.b64decode(key)
h = hashlib.sha256(der).hexdigest()[:32]
print("".join(chr(ord("a") + int(c, 16)) for c in h))
PY
)"
# Google Chrome installs the signed CRX from extension/chrome instead (see
# extension/chrome-policy.sh). A packed extension takes its ID from the signing key.
CRX_ID="$(python3 "$REPO/extension/chrome/crx_info.py" "$REPO/extension/chrome/browser-picker-bridge.crx" | cut -d' ' -f1)"
echo "Extension ID: $EXT_ID (Google Chrome policy install: $CRX_ID)"

# Write the host manifest into every Chromium-family profile dir that exists.
read -r -d '' MANIFEST <<JSON || true
{
  "name": "$HOST_NAME",
  "description": "Browser Picker bridge native host",
  "path": "$BIN/browser-picker-host",
  "type": "stdio",
  "allowed_origins": [
    "chrome-extension://$EXT_ID/",
    "chrome-extension://$CRX_ID/"
  ]
}
JSON

install_manifest() {  # <config-dir>
  mkdir -p "$1/NativeMessagingHosts"
  printf '%s\n' "$MANIFEST" > "$1/NativeMessagingHosts/$HOST_NAME.json"
  echo "  installed host manifest -> $1/NativeMessagingHosts/$HOST_NAME.json"
}

installed=0
chrome_installed=0
for chrome in google-chrome-stable google-chrome; do
  command -v "$chrome" >/dev/null 2>&1 && chrome_installed=1
done
config="${XDG_CONFIG_HOME:-$HOME/.config}"
# Ardia shares one Chromium data directory across its profiles.
ardia_root="${ARDIA_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/ardia-gpui}"
if [ -d "$ardia_root/Chromium" ] || command -v ardia >/dev/null 2>&1; then
  install_manifest "$ardia_root/Chromium"
  installed=$((installed + 1))
  python3 "$REPO/extension/ardia.py" enable
fi

# Share native profile roots with discovery. Opera has launcher-only entries.
roots="$(python3 - "$REPO/bin/browser-picker-profiles" "$config" <<'PY'
import os, runpy, shutil, sys
browsers = runpy.run_path(sys.argv[1])["CHROMIUM"]
opera = (("Opera", "opera opera-stable", "opera"),
         ("Opera Beta", "opera-beta", "opera-beta"),
         ("Opera Developer", "opera-developer", "opera-developer"))
seen = set()
for _, commands, folder in (*browsers, *opera):
    path = os.path.join(sys.argv[2], folder)
    if path not in seen and (os.path.isdir(path) or any(map(shutil.which, commands.split()))):
        print(path)
        seen.add(path)
PY
)"
while IFS= read -r dir; do
  [ -n "$dir" ] || continue
  install_manifest "$dir"
  installed=$((installed + 1))
done <<< "$roots"

# Custom data dirs Chromium web apps run in. Two sources, deduped: (1) --user-data-dir in
# the web-app .desktop launchers, and (2) any ~/.config/chromium-* dir — some apps use a
# dedicated dir that ISN'T registered via a .desktop file (e.g. WhatsApp personal/business),
# and Chromium's native-host search is per data dir, so the manifest must live in each.
while IFS= read -r dir; do
  [ -n "$dir" ] || continue
  install_manifest "$dir"
  installed=$((installed + 1))
done < <( { grep -hoE -- '--user-data-dir=[^ ]+' "$HOME/.local/share/applications/"*.desktop 2>/dev/null \
              | sed 's/--user-data-dir=//' || true
            for d in "$HOME"/.config/chromium-*; do
              if [ -d "$d" ]; then printf '%s\n' "$d"; fi
            done
          } | sort -u )

[ "$installed" -gt 0 ] || echo "  (no Chromium-family config dirs found yet — run a browser once, then re-run)"

# --- Auto-load via the browser flags file (the omarchy mechanism) -----------------------
# Idempotently ensure $EXTDIR is in the flags file's --load-extension list.
ensure_load_extension() {  # <flags-file>
  local conf="$1"
  mkdir -p "$(dirname "$conf")"
  if [ ! -f "$conf" ]; then
    printf -- '--load-extension=%s\n' "$EXTDIR" > "$conf"
    echo "  created $conf"
  elif grep -qF -- "$EXTDIR" "$conf"; then
    echo "  already enabled in $conf"
  elif grep -q -- '--load-extension=' "$conf"; then
    sed -i --follow-symlinks "s#\(--load-extension=[^[:space:]]*\)#\1,$EXTDIR#" "$conf"
    echo "  added to --load-extension in $conf"
  else
    printf -- '--load-extension=%s\n' "$EXTDIR" >> "$conf"
    echo "  appended --load-extension to $conf"
  fi
}

echo "Enabling auto-load via browser flags files:"
migrate_load_extension
ensure_load_extension "$HOME/.config/chromium-flags.conf"   # primary (plain chromium)
# Arch's Brave wrapper reads this file even on a fresh installation.
brave_flags=""
for brave in brave brave-browser brave-browser-stable; do
  if command -v "$brave" >/dev/null 2>&1; then
    brave_flags="$config/brave-flags.conf"
    ensure_load_extension "$brave_flags"
    break
  fi
done
# Also extend any other browser flags file that already manages --load-extension (e.g.
# omarchy's brave setup), so those browsers pick the bridge up too.
for conf in "$HOME"/.config/*-flags.conf; do
  [ -e "$conf" ] || continue
  [ "$conf" = "$HOME/.config/chromium-flags.conf" ] && continue
  [ "$conf" = "$brave_flags" ] && continue
  grep -q -- '--load-extension=' "$conf" 2>/dev/null && ensure_load_extension "$conf"
done

cat <<EOF

Restart the browser and web apps, then check chrome://extensions for the bridge (ID $EXT_ID).
If your browser ignores --load-extension, enable Developer mode and Load unpacked: $EXTDIR
EOF

if [ "$chrome_installed" = 1 ] && ! "$REPO/extension/chrome-policy.sh" status >/dev/null 2>&1; then
  cat <<EOF

Google Chrome ignores --load-extension. To add the bridge to every Chrome profile
through Chrome's managed policy, run this in a terminal (it uses sudo):
  $REPO/extension/chrome-policy.sh enable
EOF
fi

if [ -f "$REPO/bin/browser-picker-bridge-status" ]; then
  echo
  python3 "$REPO/bin/browser-picker-bridge-status" --summary || true
fi
