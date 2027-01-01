#!/usr/bin/env python3
"""Opening links in a named Ardia profile, with the ardia and hyprctl commands faked."""
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import unittest
from unittest.mock import patch

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bin", "browser-picker-profiles")
loader = importlib.machinery.SourceFileLoader("bpprofiles", SRC)
spec = importlib.util.spec_from_loader("bpprofiles", loader)
bpprofiles = importlib.util.module_from_spec(spec)
loader.exec_module(bpprofiles)

COMMAND = "ardia browse open --profile 'Work Space'"
PROFILES = [{"id": "p-home", "name": "Home"}, {"id": "p-work", "name": "Work Space"}]


def window(wid, profile, focused=False, kind="normal"):
    return {"id": wid, "profile": profile, "focused": focused, "kind": kind}


class OpenArdia(unittest.TestCase):
    def open(self, windows, profiles=PROFILES, command=COMMAND, urls=("https://a.test", "https://b.test"), fail=None):
        calls = []

        def fake(argv, **_kwargs):
            self.assertEqual((argv[0], argv[-1]), ("ardia", "--json"))
            args = argv[1:-1]
            calls.append(args)
            if fail and fail in args:
                raise subprocess.CalledProcessError(1, argv)
            reply = {"profiles.list": profiles, "windows": windows}.get(args[-1], {})
            return json.dumps(reply).encode()

        with patch.object(bpprofiles.subprocess, "check_output", fake), \
                patch.object(bpprofiles, "focus_ardia_hyprland") as focus:
            status = bpprofiles.main(["open-ardia", command, *urls])
        self.assertEqual(focus.called, status == 0)
        return status, calls[2:]

    def test_prefers_a_window_already_on_the_profile(self):
        status, calls = self.open([window("w1", "p-home", True), window("w2", "p-work")])
        self.assertEqual(status, 0)
        self.assertEqual(calls, [
            ["tabs", "open", "--window", "w2", "--profile", "p-work", "--activate",
             "https://a.test", "https://b.test"],
            ["call", "windows.focus", "-p", "window=w2"],
        ])

    def test_switches_the_focused_window_when_none_match(self):
        status, calls = self.open([window("w1", "p-home"), window("w2", "p-home", True),
                                   window("w3", "p-work", kind="popup")], urls=())
        self.assertEqual(status, 0)
        self.assertEqual(calls[0], ["call", "windows.switchProfile", "-p", "window=w2", "-p", "profile=p-work"])
        self.assertEqual(calls[1][-2:], ["--activate", "ardia://newtab"])

    def test_reports_failure(self):
        ok = [window("w1", "p-work")]
        for label, kwargs in {
            "no window": {"windows": []},
            "unknown profile": {"windows": ok, "profiles": PROFILES[:1]},
            "ambiguous profile": {"windows": ok, "profiles": PROFILES + [{"id": "p-2", "name": "Work Space"}]},
            "other command": {"windows": ok, "command": "firefox -P Work"},
            "tab failed": {"windows": ok, "fail": "tabs"},
        }.items():
            with self.subTest(label):
                self.assertEqual(self.open(**kwargs)[0], 1)


class FocusHyprland(unittest.TestCase):
    def focus(self, clients):
        with patch.dict(os.environ, {"HYPRLAND_INSTANCE_SIGNATURE": "x"}), \
                patch.object(bpprofiles.shutil, "which", return_value="/usr/bin/hyprctl"), \
                patch.object(bpprofiles.subprocess, "check_output", return_value=json.dumps(clients).encode()), \
                patch.object(bpprofiles.subprocess, "run") as run:
            bpprofiles.focus_ardia_hyprland()
        return run.called

    def test_only_raises_an_unambiguous_window(self):
        ardia = {"class": "ardia", "mapped": True}
        self.assertTrue(self.focus([ardia, {"class": "kitty", "mapped": True}]))
        self.assertFalse(self.focus([ardia, ardia]))
        self.assertFalse(self.focus([]))


if __name__ == "__main__":
    unittest.main()
