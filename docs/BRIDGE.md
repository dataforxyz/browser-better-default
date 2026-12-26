# Web-app link bridge

The optional Chromium extension routes HTTP(S) links that open a new tab or window
from a Chromium web app (`chromium --app=<url>`) through Browser Picker and its rules.

## Install

```sh
./install.sh --with-bridge           # core install + bridge
extension/install-bridge.sh          # bridge only, after core install
```

`BROWSER_PICKER_INSTALL_BRIDGE=1 ./install.sh` also opts in. The installer registers the
native host in known Chromium-family config directories and discovered web-app data
directories. It adds the extension to `--load-extension` in
`~/.config/chromium-flags.conf` and other browser flags files that already use that flag.

Restart the browser and web apps. On builds and launchers that support these flags files
(such as Omarchy Chromium and Brave), the extension loads automatically. After creating
new web-app data directories, rerun the bridge installer if the browser cannot find the host.

### Status detection

Run `browser-picker-bridge-status --summary` (or `--check`) to inspect saved profile
registrations, native host manifests, and auto-load launchers across Chromium, Google
Chrome, Brave, Ardia, and other native Chromium-family browsers without starting or
modifying any browser. `./install.sh`, `extension/install-bridge.sh`, and the Omarchy
setup panel use it to detect whether the bridge is already installed and flag profiles
that still need attention.

## Other native browsers

The installer creates `brave-flags.conf` for stable Brave. Arch's Brave wrapper
reads it at startup. Fully quit and reopen Brave, then check `brave://extensions`.

The installer registers the host for native Chromium and Ungoogled Chromium,
Brave (including Beta and Nightly), Chrome and Edge (including Beta and Dev),
Vivaldi and Snapshot, Helium, Thorium, and Opera (including Beta and Developer).
Host registration alone does not enable the extension. Where the launcher ignores
flags, use **Load unpacked** in the extensions manager if available.
Support depends on the build allowing native messaging and reporting app windows.
Firefox-family browsers need a different extension and host manifest. Flatpak
sandboxes need additional host integration and are outside this installer.

## Ardia

The installer registers the native host under
`$ARDIA_DATA_DIR/Chromium/NativeMessagingHosts`. Ardia's data directory defaults to
`$XDG_DATA_HOME/ardia-gpui` or `~/.local/share/ardia-gpui`.

On native Linux installs using `/usr/bin/ardia`, setup creates
`~/.local/bin/browser-picker-ardia` and points the user’s Ardia desktop entry
and existing `~/.local/lib/omarchy-ardia-webapps/omarchy-launch-webapp` helper
at it. The wrapper supplies `--load-extension` at startup. Existing graphics
flags, URLs and profile selections are preserved. No desktop automation is needed.

**Fully quit Ardia and all its web apps**, then launch from the application menu
or the updated web-app helper. The first launch determines which extensions
load for the session. Direct launches via `/usr/bin/ardia`, the Ardia CLI or
custom launchers can skip the wrapper. For those, use the wrapper for first
launch or select `extension/chromium` in **Settings → Profiles → Extensions →
Load Unpacked** for each desired profile. Verify with `ardia call extensions.list`.
Only links from app and popup windows are eligible.

To undo launcher changes, run `python3 extension/ardia.py disable` before
removing the plugin, then quit and reopen Ardia.

## Google Chrome

Google Chrome ignores `--load-extension`, and Omarchy now uses Chrome as its default
browser and for web apps. Chrome does install extensions that a machine policy lists,
which is how Omarchy adds its own extensions to Chrome. When Chrome is installed, the
Set up link handling step of **Settings → Run recommended setup** shows **Add to
Chrome**. It opens a terminal that runs the bridge installer and then `enable`, so sudo
can ask for your password. From the command line, after the bridge installer, run:

```sh
extension/chrome-policy.sh enable    # uses sudo
extension/chrome-policy.sh status    # 0 current, 3 not enabled, 4 out of date
extension/chrome-policy.sh disable   # uses sudo
```

`enable` installs three root-owned files:

- `/usr/local/share/browser-better-default/chrome/browser-picker-bridge.crx`, a signed
  copy of `extension/chromium/`
- `/usr/local/share/browser-better-default/chrome/updates.xml`, which points Chrome at it
- `/etc/opt/chrome/policies/managed/browser-better-default.json`, which force-installs
  the extension through `ExtensionInstallForcelist` for every Chrome profile on the machine

The policy uses `ExtensionInstallForcelist` so that it does not replace Omarchy's
`ExtensionSettings` policy. Chrome reads each policy from only one file, and both
policies apply together. `chrome://policy` lists the policy and `chrome://extensions`
shows the bridge as installed by your administrator. Restart Chrome and its web apps
after `enable` or `disable`.

The packed extension's ID is `phlojjfimhdfobpacjcgkdcocgepkeko`, because a CRX takes its
ID from its signing key. The bridge installer lets that ID use the native host
alongside the unpacked ID. `./install.sh` warns when the installed copy is older than the
checkout. Rerun `enable` to update it, because plugin updates cannot write root-owned
files.

You can skip the policy and instead enable **Developer mode** at `chrome://extensions`,
then choose **Load unpacked** with the `extension/chromium/` directory in each profile.
Use one loading method per profile.

### Maintainers: repacking

After changing `extension/chromium/`, bump its manifest version and run
`scripts/pack-chrome-extension <signing-key.pem>`. The signing key is not in the
repository. A different key changes the Chrome extension ID, so the script refuses one
unless you pass `--new-key`. `tests/test_chrome_policy.py` fails while the CRX and
`extension/chromium/` differ.

## Routing and permissions

The bridge checks new navigation targets with `webNavigation` and passes eligible
URLs to a local process with `nativeMessaging`. It treats source windows reported as
`app` or `popup` as web apps, accommodating Chromium builds that use either type.
Same-tab navigations, ordinary browser windows, popup destinations, and listed sign-in
hosts are left alone. A scripted flow that opens an ordinary tab from an app window can
still be routed.

The bridge closes the destination tab after the host confirms it started the picker.
If the window lookup or handoff fails, Chromium can continue loading the link.
The host sends errors to Chromium without logging URLs. Older installations may still
have a `~/.cache/browser-picker/bridge.log` file containing URLs.

The public key in the extension manifest pins the unpacked extension ID used by the
native host. The bridge supports Chromium-family browsers, including Google Chrome
through the policy above.

## Uninstall

1. Remove the extension path from `--load-extension=` in the flags files the installer
   edited, or remove the extension in `chrome://extensions` if you loaded it manually.
   If you enabled the Google Chrome policy, run `extension/chrome-policy.sh disable`.
2. Delete `NativeMessagingHosts/com.dataforxyz.browser_picker.json` from the browser
   config and web-app data directories where the installer wrote it.
3. Remove `~/.local/bin/browser-picker-host` and restart the browser and web apps.
