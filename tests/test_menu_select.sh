#!/usr/bin/env bash
set -euo pipefail
adapter="$(dirname "$0")/../bin/browser-picker-menu-select"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export PATH="$tmp:$PATH"
cat > "$tmp/omarchy-menu-select" <<'MENU'
#!/usr/bin/env bash
case "$2" in
  stall) exec sleep 5 ;;
  error) exit 2 ;;
  *) echo "$2" ;;
esac
MENU
chmod +x "$tmp/omarchy-menu-select"
[[ $("$adapter" <<< Firefox) == Firefox ]]
status=0
"$adapter" <<< error || status=$?
[[ $status == 2 ]]
status=0
BROWSER_PICKER_MENU_TIMEOUT=0.1 timeout 2 "$adapter" <<< stall || status=$?
[[ $status == 1 ]]
