#!/usr/bin/env bash
# Run the full local test suite: lint + syntax + unit tests.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."

if command -v shellcheck >/dev/null 2>&1; then
  echo "== shellcheck =="
  shellcheck -S warning \
    "$ROOT/bin/browser-picker" \
    "$ROOT/bin/browser-picker-menu-select" \
    "$ROOT/install.sh" \
    "$ROOT/extension/install-bridge.sh" \
    "$ROOT/extension/chrome-policy.sh" \
    "$ROOT/scripts/pack-chrome-extension" \
    "$HERE"/*.sh
else
  echo "== shellcheck (skipped: not installed) =="
fi

echo "== bash syntax =="
# bash -n reads only its first file, so check each one.
for script in "$ROOT/bin/browser-picker" "$ROOT/bin/browser-picker-menu-select" "$ROOT/install.sh" \
  "$ROOT/extension/install-bridge.sh" "$ROOT/extension/chrome-policy.sh" "$ROOT/scripts/pack-chrome-extension"; do
  bash -n "$script"
done

echo "== python compile =="
python3 -m py_compile \
  "$ROOT/bin/browser-picker-apps" \
  "$ROOT/bin/browser-picker-rules" \
  "$ROOT/bin/browser-picker-editor-data" \
  "$ROOT/bin/browser-picker-recommend" \
  "$ROOT/bin/browser-picker-profiles" \
  "$ROOT/bin/browser_picker_profile_shortcuts.py" \
  "$ROOT/bin/browser-picker-bridge-status" \
  "$ROOT/bin/browser-picker-host" \
  "$ROOT/extension/ardia.py" \
  "$ROOT/extension/chrome/crx_info.py"

echo "== bash unit tests =="
bash "$HERE/test_matching.sh"
bash "$HERE/test_menu_select.sh"
bash "$HERE/test_install.sh"
bash "$HERE/test_picker_apps.sh"

echo "== python unit tests =="
python3 "$HERE/test_apps.py"
python3 "$HERE/test_ardia_open.py"
python3 "$HERE/test_raise_window.py"
python3 "$HERE/test_rules.py"
python3 "$HERE/test_editor_data.py"
python3 "$HERE/test_recommend.py"

echo "== bridge tests =="
node "$HERE/test_bridge.js"
python3 "$HERE/test_bridge_host.py"
python3 "$HERE/test_bridge_status.py"
python3 "$HERE/test_chrome_policy.py"

echo "ALL TESTS PASSED"
