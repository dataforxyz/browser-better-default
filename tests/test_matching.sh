#!/usr/bin/env bash
# Unit tests for browser-picker's matches() and private_flag().
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../bin/browser-picker disable=SC1091
source "$HERE/../bin/browser-picker"   # main is guarded, so this only loads functions

fail=0

check() {  # <desc> <match|no> <pattern> <url>
  local desc="$1" want="$2" pat="$3" url="$4" got
  if matches "$pat" "$url"; then got=match; else got=no; fi
  if [ "$got" != "$want" ]; then
    printf 'FAIL: %-22s pat=%q url=%q  want=%s got=%s\n' "$desc" "$pat" "$url" "$want" "$got"
    fail=1
  fi
}

# boundary-aware plain matching
check "exact host"        match "github.com"          "https://github.com/x"
check "host child path"   match "github.com/org/repo" "https://github.com/org/repo/issues/3"
check "repo root"         match "github.com/org/repo" "https://github.com/org/repo"
check "not repo-staging"  no    "github.com/org/repo" "https://github.com/org/repo-staging"
check "left boundary"     no    "repo"                "https://github.com/myorg/test-repo"
check "repo exact seg"    match "repo"                "https://github.com/myorg/repo"
check "subdomain spoof"   no    "github.com"          "https://github.com.evil.com/"
check "prefix spoof"      no    "github.com"          "https://notgithub.com/"
check "port boundary"     match "github.com"          "https://github.com:443/x"
check "query boundary"    match "github.com/a"        "https://github.com/a?ref=1"

# glob
check "glob middle"       match "*.corp.example.com*" "https://mail.corp.example.com/x"
check "glob no match"     no    "*.corp.example.com*" "https://example.org/x"

# regex
check "regex alt"         match "regex:^https://(mail|cal)\.google\.com/" "https://cal.google.com/r/0"
check "regex no match"    no    "regex:^https://(mail|cal)\.google\.com/" "https://drive.google.com/"

# trailing-slash prefix
check "prefix slash"      match "internal/"           "https://host/internal/a/b"

# private_flag
pf() { local got; got="$(private_flag "$1")"; [ "$got" = "$2" ] || { printf 'FAIL: private_flag %q -> %s (want %s)\n' "$1" "$got" "$2"; fail=1; }; }
pf 'chromium --profile-directory="Profile 3"' '--incognito'
pf 'brave'                                     '--incognito'
pf 'firefox -P "default"'                      '--private-window'
pf 'zen-browser -P "Default (release)"'        '--private-window'

pf 'flatpak run org.mozilla.firefox' '--private-window'
pf 'floorp -P "Work"' '--private-window'
pf 'microsoft-edge-stable' '--inprivate'
pf 'opera' '--private'
pf 'vivaldi --profile-directory="firefox"' '--incognito'
pf "'/usr/bin/firefox' -P \"Work\"" '--private-window'
pf '"/opt/My Browsers/firefox" -P "Work"' '--private-window'
pf '/opt/My\ Browsers/firefox -P "Work"' '--private-window'
pf "flatpak run --branch=stable 'org.mozilla.firefox'" '--private-window'
pf 'env MOZ_ENABLE_WAYLAND=1 "/usr/bin/firefox" -P "Work"' '--private-window'
pf '"/usr/bin/google-chrome-stable" --profile-directory="Default"' '--incognito'
pf 'flatpak run com.microsoft.Edge' '--inprivate'
pf 'flatpak run com.opera.Opera' '--private'
for cmd in \
  ardia \
  'ardia browse open --profile Work' \
  /usr/bin/ardia \
  qutebrowser \
  'custom-wrapper --flag' \
  '"/usr/bin/unknown-browser" --profile default' \
  "'/usr/bin/firefox" \
  'firefox; rm -rf /' \
  'flatpak run --command=sh org.mozilla.firefox' \
  ''; do
  if private_flag "$cmd"; then echo "FAIL: private flag should fail closed for $cmd"; fail=1; fi
done

# Capture detached launches without starting a browser.
if ! (
  calls=()
  helper_bin() { echo mock_profiles; }
  mock_profiles() { calls+=("$*"); }
  notify() { :; }
  cmd="ardia browse open --profile 'Work Space'"
  launch "$cmd" https://example.org/a https://example.org/b
  if launch_private "$cmd" https://example.org/private; then exit 1; fi
  [[ ${#calls[@]} == 1 &&
     ${calls[0]} == "open-ardia $cmd https://example.org/a https://example.org/b" ]]
); then
  echo "FAIL: Ardia profile launch or private guard"
  fail=1
fi

# Gecko --private-window only binds one URL, so multi-link private launches fail closed.
if ! (
  launched=()
  launch() { launched+=("$*"); }
  notify() { :; }
  launch_private 'firefox -P "Work"' https://example.org/a
  if launch_private 'firefox -P "Work"' https://example.org/a https://example.org/b; then exit 1; fi
  launch_private 'chromium --profile-directory="Profile 3"' https://example.org/a https://example.org/b
  [[ ${#launched[@]} == 2 &&
     ${launched[0]} == 'firefox -P "Work" --private-window https://example.org/a' &&
     ${launched[1]} == 'chromium --profile-directory="Profile 3" --incognito https://example.org/a https://example.org/b' ]]
); then
  echo "FAIL: Gecko multi-link private launch guard"
  fail=1
fi

mp() { local got; got="$(menu_prompt "$1")"; [ "$got" = "$2" ] || { printf 'FAIL: menu_prompt %q -> %s (want %s)\n' "$1" "$got" "$2"; fail=1; }; }
mp 'https://example.com/path?token=secret#frag' 'Open https://example.com/path in…'
mp '' 'Open link in…'

[ "$fail" -eq 0 ] && echo "test_matching.sh: all passed"
exit "$fail"
