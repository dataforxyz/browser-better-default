import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CHECK = ROOT / "bin/browser-picker-bridge-status"
EXT_DIR = ROOT / "extension/chromium"
UNPACKED = "jkkcaokngpedfggcpjmmnhljbejiigdf"
PACKAGED = "phlojjfimhdfobpacjcgkdcocgepkeko"


def write_host(base, host_bin, origins):
    manifest = base / "NativeMessagingHosts/com.dataforxyz.browser_picker.json"
    manifest.parent.mkdir(parents=True, exist_ok=True)
    manifest.write_text(json.dumps({
        "name": "com.dataforxyz.browser_picker",
        "path": str(host_bin),
        "type": "stdio",
        "allowed_origins": [f"chrome-extension://{eid}/" for eid in origins],
    }))


def write_browser_profiles(base, key, names, *, relative_path=False):
    profiles = {}
    for name in names:
        profiles[name] = {"name": name}
        folder = base / name
        folder.mkdir(parents=True, exist_ok=True)
        location = folder / "Extensions" / key / "1"
        location.mkdir(parents=True, exist_ok=True)
        if name != "broken":
            (location / "manifest.json").write_text("{}")
        entry = {
            "path": f"{key}/1" if relative_path else str(location),
            "disable_reasons": [1] if name == "disabled" else [],
        }
        settings = {} if name == "missing" else {key: entry}
        (folder / "Preferences").write_text("{}")
        (folder / "Secure Preferences").write_text(
            "{" if name == "unreadable" else json.dumps({"extensions": {"settings": settings}})
        )
    (base / "Local State").write_text(json.dumps({"profile": {"info_cache": profiles}}))


class BridgeStatus(unittest.TestCase):
    def test_profile_registration_across_chromium_chrome_brave_and_ardia(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            config = home / ".config"
            data = home / ".local/share"
            host_bin = home / ".local/bin/browser-picker-host"
            host_bin.parent.mkdir(parents=True, exist_ok=True)
            host_bin.write_text("#!/bin/sh\nexit 0\n")
            host_bin.chmod(0o755)

            # Chromium + Chrome: 5 states each
            for folder, key, rel in (
                ("chromium", UNPACKED, False),
                ("google-chrome", PACKAGED, True),
            ):
                base = config / folder
                write_browser_profiles(
                    base, key, ("working", "missing", "broken", "disabled", "unreadable"),
                    relative_path=rel,
                )
                write_host(base, host_bin, (UNPACKED, PACKAGED))

            # Brave: 1 broken profile + brave-flags.conf configured
            brave = config / "BraveSoftware/Brave-Browser"
            write_browser_profiles(brave, UNPACKED, ("broken",))
            write_host(brave, host_bin, (UNPACKED, PACKAGED))
            (config / "brave-flags.conf").write_text(f"--load-extension={EXT_DIR}\n")

            # Chromium flags configured
            (config / "chromium-flags.conf").write_text(f"--load-extension={EXT_DIR}\n")

            # Chrome policy configured
            policy_dir = home / "policy"
            policy_dir.mkdir(parents=True)
            (policy_dir / "browser-better-default.json").write_text(
                json.dumps({"ExtensionInstallForcelist": [f"{PACKAGED};file:///tmp/updates.xml"]})
            )

            # Ardia: Default + named session profile (one working, one missing), wrapper configured
            ardia_root = data / "ardia-gpui"
            ardia_chrom = ardia_root / "Chromium"
            write_browser_profiles(ardia_chrom, UNPACKED, ("Default", "Profile p-work"))
            # Force Profile p-work to be missing and give both friendly names in session.json
            (ardia_chrom / "Profile p-work/Secure Preferences").write_text(json.dumps({"extensions": {"settings": {}}}))
            (ardia_root / "session.json").write_text(json.dumps({
                "profiles": {
                    "default": {"name": "Personal"},
                    "p-work": {"name": "Work"},
                }
            }))
            write_host(ardia_chrom, host_bin, (UNPACKED, PACKAGED))
            wrapper = home / ".local/bin/browser-picker-ardia"
            wrapper.write_text("#!/bin/sh\n# Browser Picker Ardia launcher\nexec /usr/bin/ardia \"$@\"\n")
            wrapper.chmod(0o755)
            desktop = data / "applications/ardia.desktop"
            desktop.parent.mkdir(parents=True, exist_ok=True)
            desktop.write_text(f"[Desktop Entry]\nExec={wrapper} %U\n")

            # Unlaunched browser with only NativeMessagingHosts dir -> must be ignored (no false alarm)
            (config / "microsoft-edge/NativeMessagingHosts").mkdir(parents=True)

            # Manual Chromium-family browser (Vivaldi) with 1 missing profile -> reported, but not bar-alarming
            vivaldi = config / "vivaldi"
            write_browser_profiles(vivaldi, UNPACKED, ("missing",))
            write_host(vivaldi, host_bin, (UNPACKED, PACKAGED))

            env = {
                "PATH": "/usr/bin:/bin",
                "HOME": str(home),
                "XDG_CONFIG_HOME": str(config),
                "XDG_DATA_HOME": str(data),
                "BROWSER_PICKER_CHROME_POLICY_DIR": str(policy_dir),
            }
            result = json.loads(subprocess.check_output(["python3", str(CHECK)], env=env))

            self.assertTrue(result["bridgeInstalled"])
            for browser in ("chromium", "chrome"):
                self.assertEqual(result[browser]["total"], 5)
                self.assertEqual(result[browser]["installed"], 1)
                self.assertTrue(result[browser]["hostInstalled"])
                self.assertTrue(result[browser]["launcherConfigured"])
                self.assertEqual(result[browser]["affected"], ["missing", "broken", "disabled", "unreadable"])
                self.assertEqual(
                    [s.split(": ")[1] for s in result[browser]["issues"]],
                    ["missing", "broken extension path", "disabled", "could not read preferences"],
                )

            self.assertEqual(result["brave"]["total"], 1)
            self.assertEqual(result["brave"]["installed"], 0)
            self.assertTrue(result["brave"]["launcherConfigured"])
            self.assertEqual(result["brave"]["issues"], ["broken (broken): broken extension path"])

            self.assertEqual(result["ardia"]["total"], 2)
            self.assertEqual(result["ardia"]["installed"], 1)
            self.assertTrue(result["ardia"]["hostInstalled"])
            self.assertTrue(result["ardia"]["launcherConfigured"])
            self.assertEqual(result["ardia"]["issues"], ["Work (Profile p-work): missing"])
            self.assertEqual(result["ardia"]["affected"], ["Profile p-work"])
            self.assertEqual(result["ardia"]["affectedProfiles"], [{"folder": "Profile p-work", "name": "Work"}])

            browser_ids = [b["id"] for b in result["browsers"]]
            self.assertEqual(browser_ids, ["chromium", "chrome", "brave", "ardia", "vivaldi"])
            vivaldi_entry = [b for b in result["browsers"] if b["id"] == "vivaldi"][0]
            self.assertEqual(vivaldi_entry["attentionCount"], 0)  # manual browser missing does not raise bar alarm

            # Summary and --check flags
            summary = subprocess.check_output(["python3", str(CHECK), "--summary"], env=env, text=True)
            self.assertIn("Web-app bridge (installed):", summary)
            self.assertIn("Ardia 1/2", summary)
            self.assertIn("Brave 0/1", summary)

            check_run = subprocess.run(["python3", str(CHECK), "--check"], env=env, capture_output=True, text=True)
            self.assertEqual(check_run.returncode, 1)

    def test_uninstalled_bridge_and_all_healthy_check(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            config = home / ".config"
            data = home / ".local/share"
            write_browser_profiles(config / "chromium", UNPACKED, ("missing",))
            env = {
                "PATH": "/usr/bin:/bin",
                "HOME": str(home),
                "XDG_CONFIG_HOME": str(config),
                "XDG_DATA_HOME": str(data),
                "BROWSER_PICKER_CHROME_POLICY_DIR": str(home / "no-policy"),
            }
            result = json.loads(subprocess.check_output(["python3", str(CHECK)], env=env))
            self.assertFalse(result["bridgeInstalled"])
            self.assertEqual(result["chromium"]["installed"], 0)
            self.assertIn("Native messaging host not installed.", result["chromium"]["setupIssues"])
            self.assertIn("Auto-load flag missing in chromium-flags.conf.", result["chromium"]["setupIssues"])
            check_run = subprocess.run(["python3", str(CHECK), "--check"], env=env, capture_output=True, text=True)
            self.assertEqual(check_run.returncode, 3)

            # Now make chromium completely healthy -> --check returns 0
            host_bin = home / ".local/bin/browser-picker-host"
            host_bin.parent.mkdir(parents=True)
            host_bin.write_text("#!/bin/sh\nexit 0\n")
            host_bin.chmod(0o755)
            write_browser_profiles(config / "chromium", UNPACKED, ("working",))
            write_host(config / "chromium", host_bin, (UNPACKED,))
            (config / "chromium-flags.conf").write_text(f"--load-extension={EXT_DIR}\n")
            check_run = subprocess.run(["python3", str(CHECK), "--check"], env=env, capture_output=True, text=True)
            self.assertEqual(check_run.returncode, 0, check_run.stdout)
            self.assertIn("Chromium 1/1 ready", check_run.stdout)

            # install.sh --refresh detects the installed bridge instead of prompting to install it.
            install_out = subprocess.check_output(
                ["bash", str(ROOT / "install.sh"), "--no-bridge", "--refresh"],
                env=env, text=True,
            )
            self.assertIn("Web-app bridge (installed): Chromium 1/1 ready", install_out)
            self.assertNotIn("Optional: Chromium/omarchy web-app windows", install_out)
            self.assertTrue((home / ".local/bin/browser-picker-bridge-status").is_symlink())


if __name__ == "__main__":
    unittest.main()
