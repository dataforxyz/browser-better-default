"""Check the packed Chrome bridge and the opt-in policy installer without root."""

import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "extension/chromium"
CRX = ROOT / "extension/chrome/browser-picker-bridge.crx"
POLICY_SCRIPT = ROOT / "extension/chrome-policy.sh"
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "extension/chrome"))
from crx_info import read_crx  # noqa: E402

# The packed CRX must carry exactly the unpacked extension, minus its pinned key.
ext_id, version, archive = read_crx(CRX)
assert re.fullmatch(r"[a-p]{32}", ext_id), ext_id
source_manifest = json.loads((SRC / "manifest.json").read_text())
source_manifest.pop("key")
source_manifest["update_url"] = "file:///usr/local/share/browser-better-default/chrome/updates.xml"
packed_manifest = json.loads(archive.read("manifest.json"))
assert packed_manifest == source_manifest, "repack: scripts/pack-chrome-extension <key.pem>"
assert version == source_manifest["version"]
source_files = sorted(p.name for p in SRC.iterdir() if p.is_file())
assert sorted(archive.namelist()) == source_files, (archive.namelist(), source_files)
for name in source_files:
    if name != "manifest.json":
        assert archive.read(name) == (SRC / name).read_bytes(), f"{name} changed; repack the CRX"


def run(args, env, check=True):
    return subprocess.run(args, env=env, capture_output=True, text=True, check=check)


with tempfile.TemporaryDirectory() as temp:
    temp = Path(temp)
    policy_dir = temp / "etc/opt/chrome/policies/managed"
    share_dir = temp / "share/browser-better-default/chrome"
    env = {
        **os.environ,
        "BROWSER_PICKER_CHROME_ROOTLESS": "1",
        "BROWSER_PICKER_CHROME_POLICY_DIR": str(policy_dir),
        "BROWSER_PICKER_CHROME_SHARE_DIR": str(share_dir),
    }
    assert run([POLICY_SCRIPT, "status"], env, check=False).returncode == 3

    # An existing policy directory keeps its own mode.
    policy_dir.mkdir(parents=True, mode=0o750)
    policy_dir.chmod(0o750)
    run([POLICY_SCRIPT, "enable"], env)
    assert policy_dir.stat().st_mode & 0o777 == 0o750
    policy = json.loads((policy_dir / "browser-better-default.json").read_text())
    updates_url = (share_dir / "updates.xml").as_uri()
    assert policy == {"ExtensionInstallForcelist": [f"{ext_id};{updates_url}"]}, policy
    app = ET.parse(share_dir / "updates.xml").getroot()[0]
    check = app[0]
    assert app.get("appid") == ext_id
    assert check.get("codebase") == (share_dir / "browser-picker-bridge.crx").as_uri()
    assert check.get("version") == version
    assert (share_dir / "browser-picker-bridge.crx").read_bytes() == CRX.read_bytes()
    assert run([POLICY_SCRIPT, "status"], env).returncode == 0

    # A newer checkout or an interrupted enable is reported until enable runs again.
    (share_dir / "browser-picker-bridge.crx").write_bytes(b"older")
    assert run([POLICY_SCRIPT, "status"], env, check=False).returncode == 4
    run([POLICY_SCRIPT, "enable"], env)
    assert run([POLICY_SCRIPT, "status"], env).returncode == 0
    (share_dir / "updates.xml").unlink()
    assert run([POLICY_SCRIPT, "status"], env, check=False).returncode == 4
    run([POLICY_SCRIPT, "enable"], env)

    run([POLICY_SCRIPT, "disable"], env)
    assert not (policy_dir / "browser-better-default.json").exists()
    assert not share_dir.parent.exists()
    assert run([POLICY_SCRIPT, "status"], env, check=False).returncode == 3

    # Root writes never follow a planted symlink.
    target = temp / "elsewhere"
    target.mkdir()
    policy_dir.rmdir()
    policy_dir.symlink_to(target)
    result = run([POLICY_SCRIPT, "enable"], env, check=False)
    assert result.returncode != 0 and "not a plain directory" in result.stderr, result
    assert not any(target.iterdir())

with tempfile.TemporaryDirectory() as home:
    home = Path(home)
    fake_bin = home / "fake-bin"
    fake_bin.mkdir()
    chrome = fake_bin / "google-chrome-stable"
    chrome.write_text("#!/bin/sh\nexit 0\n")
    chrome.chmod(0o755)
    env = {
        key: value for key, value in os.environ.items()
        if not key.startswith("XDG_") and key != "HOME"
    }
    env.update({
        "HOME": str(home),
        "PATH": f"{fake_bin}:/usr/bin:/bin",
        "BROWSER_PICKER_CHROME_ROOTLESS": "1",
        "BROWSER_PICKER_CHROME_POLICY_DIR": str(home / "policy"),
        "BROWSER_PICKER_CHROME_SHARE_DIR": str(home / "share"),
    })
    env.pop("ARDIA_DATA_DIR", None)
    system = home / "system"
    env["XDG_DATA_DIRS"] = str(system)
    entry = system / "applications/ardia.desktop"
    entry.parent.mkdir(parents=True)
    desktop = "[Desktop Entry]\nExec=/usr/bin/ardia --gpu %U\n"
    entry.write_text(desktop)
    helper = home / ".local/lib/omarchy-ardia-webapps/omarchy-launch-webapp"
    helper.parent.mkdir(parents=True)
    script = '#!/bin/sh\nexec /usr/bin/ardia --profile-directory="$profile" --app="$url"\n'
    helper.write_text(script)
    helper.chmod(0o755)
    ardia = fake_bin / "ardia"
    ardia.symlink_to(chrome)
    (fake_bin / "brave").symlink_to(chrome)
    folders = ("vivaldi-snapshot", "microsoft-edge-beta", "BraveSoftware/Brave-Browser-Nightly",
               "net.imput.helium", "thorium", "opera-developer", "google-chrome-unstable")
    for folder in folders:
        (home / ".config" / folder).mkdir(parents=True)
    result = run([ROOT / "extension/install-bridge.sh"], env)
    # Chrome has not run yet, but its host manifest is ready, admitting both IDs.
    host = json.loads(
        (home / ".config/google-chrome/NativeMessagingHosts/com.dataforxyz.browser_picker.json").read_text()
    )
    assert ext_id in " ".join(host["allowed_origins"]), host
    assert len(host["allowed_origins"]) == 2
    manifest = "Chromium/NativeMessagingHosts/com.dataforxyz.browser_picker.json"
    assert json.loads((home / ".local/share/ardia-gpui" / manifest).read_text()) == host
    wrapper = home / ".local/bin/browser-picker-ardia"
    local = home / ".local/share/applications/ardia.desktop"
    assert os.access(wrapper, os.X_OK) and str(SRC) in wrapper.read_text()
    assert local.read_text().endswith(desktop.replace("/usr/bin/ardia", str(wrapper)))
    assert helper.read_text() == script.replace("/usr/bin/ardia", str(wrapper))
    assert os.access(helper, os.X_OK) and entry.read_text() == desktop
    run([sys.executable, ROOT / "extension/ardia.py", "disable"], env)
    assert not local.exists() and not wrapper.exists() and helper.read_text() == script
    local.write_text(desktop)
    for _ in range(2):
        run([sys.executable, ROOT / "extension/ardia.py", "enable"], env)
    assert local.read_text() == desktop.replace("/usr/bin/ardia", str(wrapper))
    run([sys.executable, ROOT / "extension/ardia.py", "disable"], env)
    assert local.read_text() == desktop

    env["XDG_DATA_HOME"] = str(home / "custom data")
    run([ROOT / "extension/install-bridge.sh"], env)
    assert json.loads((home / "custom data/ardia-gpui" / manifest).read_text()) == host
    env["ARDIA_DATA_DIR"] = str(home / "Ardia override")
    run([ROOT / "extension/install-bridge.sh"], env)
    assert json.loads((home / "Ardia override" / manifest).read_text()) == host
    for folder in (*folders, "BraveSoftware/Brave-Browser"):
        path = home / ".config" / folder / Path(manifest).relative_to("Chromium")
        assert json.loads(path.read_text()) == host
    assert (home / ".config/brave-flags.conf").read_text() == f"--load-extension={SRC}\n"
    assert "chrome-policy.sh enable" in result.stdout, result.stdout

print("chrome policy: ok")
