# Configuration

browser-picker reads plain-text config files on **every** link click (no daemon, no restart):

| File | Purpose |
|------|---------|
| `~/.config/browser-picker/browsers.conf` | the browser + profile entries offered in the menu |
| `~/.config/browser-picker/rules.conf`    | smart-default rules that open matching links directly (in a browser profile or local app) |
| `~/.config/browser-picker/apps.conf`     | optional custom local app web-URL handlers and overrides |

All three files ignore blank lines and lines starting with `#`. Fields are separated by `|||`.
You normally manage these through the **Browser Better Default** app (`browser-picker-rules`),
but they're easy to edit by hand.

## browsers.conf

```
Label|||command
```

- **Label** — what shows in the menu and what rules refer to, e.g. `Chromium — Work`.
- **command** — how to launch that profile; may contain quotes. The opened URL(s) are
  appended automatically. This is a local shell command snippet, so only use entries you
  trust (do not paste someone else's config blindly).

Examples:

```
Chromium — Work|||chromium --profile-directory=Default
Chromium — Personal|||chromium --profile-directory="Profile 3"
Firefox — default-release|||firefox -P "default-release"
Zen — Default (release)|||zen-browser -P "Default (release)"
Brave|||brave
Ardia — Work|||ardia browse open --profile Work
```

Instead of writing these by hand, let the picker auto-add new profiles when it opens, or open
the editor and click **Rescan targets**. Profile detection scans installed browsers and
their profiles:

- **Chromium family** reads `profile.info_cache` in `Local State` for Chromium,
  Brave, Chrome, Edge, Vivaldi, Ungoogled Chromium, Helium and Thorium. Separate
  channels include Chrome Beta/Dev, Edge Beta/Dev, Brave Beta/Nightly and Vivaldi Snapshot.
- **Ardia** offers its default launcher and uniquely named profiles from
  `$XDG_DATA_HOME/ardia-gpui/session.json` (default data directory `~/.local/share`).
  The picker resolves saved profile names through the running browser’s CLI, opens
  links in active tabs and focuses the window. Ardia must be running with
  CLI control enabled. Private launches are blocked. Rescan after creating profiles.
- **Firefox family** reads `profiles.ini` for Firefox, Zen, LibreWolf, Waterfox,
  Floorp, Firedragon and GNU IceCat.
- **Launcher only** includes Firefox ESR, Developer Edition and Nightly, Opera
  (stable, beta and developer), GNOME Web, Falkon, qutebrowser, Midori, Pale Moon,
  SeaMonkey, Mullvad Browser, Nyxt, Konqueror, Min, Otter Browser, Angelfish,
  Dillo, NetSurf and Luakit.
- **Flatpak** entries use `flatpak run` and have a separate `(Flatpak)` label.
  The picker looks for exported user and system launchers for Chromium, Chrome,
  Brave, Edge, Vivaldi, Opera, Firefox, Zen, LibreWolf, Waterfox, Floorp, GNOME Web,
  Falkon, qutebrowser and Ungoogled Chromium. These entries open the default profile.

If no readable profile list is available, the picker offers the browser launcher.
Private choices are hidden for detected browsers without a supported private command.
A private rule for one of these browsers stops with a notification. Profile discovery
does not copy browser data or change the separate desktop shortcut sync feature.

Auto-rescan / Rescan only **adds** newly found profiles; it never deletes entries you've
added or kept by hand (so a bare `Brave` entry survives). Set
`BROWSER_PICKER_AUTO_RESCAN=0` to disable automatic updates and keep `browsers.conf` fully
manual.

## rules.conf

```
enabled|||pattern|||label[|||private]
```

- **enabled** — `1` (on) or `0` (off).
- **pattern** — matched against the full URL (see below).
- **label** — must match a browser profile label in `browsers.conf` or a detected or configured app label. If it doesn't, the editor shows
  a ⚠ and preserves the rule (it won't silently rewrite it to another profile); the picker
  skips the broken rule and falls back to the menu.
- **private** — optional `1` opens matching links in a private/incognito window.

The **first enabled rule that matches wins**, top to bottom. Use the ▲▼ buttons in the
editor (or reorder lines) to set priority — put specific rules above broad ones.

### Pattern syntax

| Form | Matches | Example |
|------|---------|---------|
| plain text | boundary-aware substring: the text bordered by start/`/`/`:` on the left and end/`/`/`?`/`#`/`:` on the right | `github.com/acme/web` matches that repo and `…/web/issues`, **not** `…/web-staging` or `notgithub.com` |
| `*` / `?` glob | glob over the whole URL | `*://*.corp.example.com/*` |
| `regex:RE` | bash regular expression over the whole URL | `regex:^https://(mail|cal)\.google\.com/` |
| `*` (alone) | everything — a **catch-all default** for unmatched links; keep it last | `1|||*|||Chromium — Work` |

Plain text is the everyday case and the safe default: `github.com/acme/web` covers the repo
and all its child pages without matching unrelated repos or look-alike domains.

### The "Unmatched links →" default

In the editor, the **Unmatched links →** dropdown sets what happens to links no rule matched:

- **Always ask (show the menu)** — the default behaviour.
- a profile — opens unmatched links there directly. This is stored as a trailing catch-all
  `1|||*|||<label>` rule, so it has the lowest priority.

### Example rules.conf

```
1|||app.t3.codes|||T3 Code
1|||github.com/acme|||Chromium — Work
1|||regex:^https://(mail|cal)\.google\.com/|||Chromium — Personal
0|||figma.com|||Chromium — Personal
1|||*|||Chromium — Personal
```

If a rule targets a local app (such as `T3 Code`) and a URL matches the pattern but is not a route that app can open (for example `https://app.t3.codes/settings`), browser-picker skips that rule and continues to later rules or the picker.

## Local apps & web apps (`apps.conf`)

Without any configuration, `browser-picker-apps` automatically discovers:

- **Installed native desktop apps** that register `x-scheme-handler/*` in XDG `.desktop` files, mapping their web URLs to deep links:
  - **T3 Code** (`app.t3.codes/threads/<env>/<thread>`, `app.t3.codes/new`, prompt links → `t3code://…`)
  - **Spotify** (`open.spotify.com` → `spotify:…`)
  - **Zoom** (`*.zoom.us/j/…`, `/w/…`, `/s/…`, `/wc/join/…` → `zoommtg://…`)
  - **Slack** (`app.slack.com/client/…`, `*.slack.com/archives/…`, `/team/…`, `/files/…` → `slack://…`). Workspace links without `team=` need the workspace to be signed in to the Slack app, because its ID is read from Slack's local state.
  - **Telegram** (`t.me/…` → `tg://…`)
  - **Discord** (`discord.com/channels/…`, `discord.gg/…` → `discord://…`)
  - **Linear**, **Notion**, **Figma**, **Microsoft Teams**, **Steam**, **Signal**, **Matrix** (`matrix.to`)
  On Hyprland, a desktop app that is already open is brought forward, even from a hidden special workspace.
- **Installed Omarchy / Chromium web apps** (`.desktop` entries launching `omarchy-launch-webapp <url> …` or Chromium-family `--app=<url>`), shown as `<Name> — Web App` only when a link matches that app's host. Google Maps, YouTube, Discord, X and Spotify web apps also match their short links and alternate addresses, such as `youtu.be` and `maps.app.goo.gl`. A rule in `rules.conf` only opens the addresses its own pattern covers. (Chromium `--app-id=` shortcuts do not store URLs in their `.desktop` files; add those in `apps.conf` if needed.)

To inspect what is detected on your machine:

```sh
browser-picker-apps list --detail
```

You can add custom local apps, `uri:` scheme rewrites, or hide an auto-discovered app in `~/.config/browser-picker/apps.conf`:

```
Label|||pattern|||command
```

- **pattern** uses boundary-aware plain text, `*`/`?` glob, or `regex:RE` (Python regex syntax in `apps.conf`, versus Bash extended regex in `rules.conf`). Reusing an auto-discovered app's `Label` with additional patterns augments it for those URLs (and overrides it on matching URLs).
- **command** is tokenized directly into `argv` and launched without an outer shell:
  - `{url}` (and `{host}`, `{path}`, `{path_no_slash}`, `{query}`, `{query_part}`, `{fragment}`, `{fragment_part}`, `{1}`…`{9}` for `regex:` groups) are substituted into argument values; if no placeholder is used, the URL is appended as the last argument. Avoid interpolating placeholders inside `sh -c` / `bash -c` script arguments (those are rejected); if you need a shell wrapper, pass `{url}` as a positional argument (`sh -c 'mycmd "$1"' _ {url}`).
  - Prefix with `uri:` to rewrite to a non-`http(s)` URI scheme and dispatch to its installed XDG handler (e.g. `uri:myapp://item/{1}`).
  - Use `disabled` as the command to hide an auto-discovered app with the same `Label` (e.g. `GitHub — Web App|||*|||disabled`).

Examples:

```
mpv|||youtube.com/watch|||mpv {url}
Element — Web App|||app.element.io|||omarchy-launch-webapp {url} --profile-directory="Profile 3"
My App|||regex:^https://app\.example\.com/items/([^/?#]+)|||uri:myapp://item/{1}
GitHub — Web App|||*|||disabled
```

To disable automatic local app or web-app discovery, set `apps=0` or `webapps=0` in `~/.config/browser-picker/settings.conf` (or export `BROWSER_PICKER_APPS=0` / `BROWSER_PICKER_WEBAPPS=0`).

## Web app profiles

Omarchy web apps can open in the last-used browser profile. **Settings → Scan web
app profiles** checks your personal launchers for supported browsers with more
than one profile. Choose a profile and click **Pin profile** to update that
launcher. Other selections stay in place while you pin each app. **Show all**
includes pinned apps so you can change their profiles. The URL and other
arguments are kept. Launchers with a custom browser data directory are skipped.
During setup, **Back** returns to optional setup and **Finish setup** closes
the wizard. Only profiles you pin are saved.

## Browser profile shortcuts

Use **Settings → Sync now** to add missing app-launcher shortcuts for Chromium,
Firefox, and Zen profiles. Existing shortcuts are kept. **Sync automatically**
adds missing shortcuts when Browser Picker scans profiles while opening a link.

## Menu command

On Omarchy Quattro, browser-picker uses the native `omarchy-menu-select` picker through the
`browser-picker-menu-select` adapter installed in `~/.local/bin`. The adapter gives the menu
720px width and 600px maximum height by default; set `BROWSER_PICKER_MENU_WIDTH` or
`BROWSER_PICKER_MENU_MAXHEIGHT` to change them. On other desktops, browser-picker uses
`omarchy-launch-walker` or `walker --dmenu` when available. Walker is not needed on Quattro. To use another dmenu-style
launcher, set `BROWSER_PICKER_MENU` to a shell command that reads options on stdin and prints
the chosen line on stdout. The prompt is available as `$BROWSER_PICKER_PROMPT`:

```sh
export BROWSER_PICKER_MENU='wofi --dmenu --prompt "$BROWSER_PICKER_PROMPT"'
# or, for another Wayland launcher:
export BROWSER_PICKER_MENU='fuzzel --dmenu --prompt "$BROWSER_PICKER_PROMPT> "'
```

For links launched from `.desktop` files, put the variable somewhere inherited by your user
session (for example your compositor/session environment), not only in an interactive shell.

## Local recommender settings

The recommender is local/offline and stores recent picks in
`~/.config/browser-picker/history.json`. It starts suggesting a default on the first repeat
by default. Tune that with `~/.config/browser-picker/settings.conf`:

```ini
threshold=3
```

`BROWSER_PICKER_SUGGEST_THRESHOLD=3` also works for environments that pass it to the picker.
The minimum effective threshold is `2`.

## Default link handler

`install.sh` registers browser-picker for `http`, `https`, and `mailto` via `xdg-settings`
and `xdg-mime`. To check or change manually:

```sh
xdg-settings get default-web-browser
xdg-mime query default x-scheme-handler/https
# revert to a single browser:
xdg-settings set default-web-browser chromium.desktop
xdg-mime default chromium.desktop x-scheme-handler/http x-scheme-handler/https
```

## Uninstall / revert

See [Uninstall](../README.md#uninstall) in the README.

## Troubleshooting

- **Nothing happens on click** — on Omarchy Quattro, reinstall browser-picker so the native-menu
  adapter is linked into `~/.local/bin`. On other desktops, install [walker](https://github.com/abenz1267/walker) or
  set `BROWSER_PICKER_MENU` to another dmenu-style command. The picker also notifies via
  `notify-send` if it can't find a menu.
- **A rule never fires** — a broader rule above it is winning. Reorder with ▲▼. Remember the
  catch-all `*` must stay last.
- **Firefox/Zen opens the wrong profile** — those browsers serve one profile at a time; if a
  different profile is already running, the link goes to it. Chromium-family handle concurrent
  profiles fine.
