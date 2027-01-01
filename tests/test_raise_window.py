#!/usr/bin/env python3
"""Raising an open desktop app after handing it a link, with hyprctl faked."""
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import unittest
from unittest.mock import patch

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bin", "browser-picker-apps")
loader = importlib.machinery.SourceFileLoader("bpapps", SRC)
spec = importlib.util.spec_from_loader("bpapps", loader)
bpapps = importlib.util.module_from_spec(spec)
loader.exec_module(bpapps)

URL = "https://app.slack.com/client/T0123ABCD/C0456EFGH"
DESKTOP = {"id": "slack.desktop", "name": "Slack", "tokens": ["slack", "%U"], "wm_class": "Slack"}


def client(address, cls="slack", mapped=True, recent=0):
    return {"address": address, "class": cls, "mapped": mapped, "focusHistoryID": recent}


class RaiseWindow(unittest.TestCase):
    def launch(self, clients, env=None, error=None):
        """Run the real launch command and return (status, launched, focus commands)."""
        registry = {"custom_order": [], "custom_by_label": {}, "disabled_patterns": {}, "webapps": [],
                    "scheme_handlers": {}, "native": [{"label": "Slack", "scheme": "slack", "desktop": DESKTOP,
                                                       "converter": bpapps._convert_slack, "source": ""}]}
        env = {"HYPRLAND_INSTANCE_SIGNATURE": "x"} if env is None else env
        with patch.dict(os.environ, env), \
                patch.object(bpapps, "build_registry", return_value=registry), \
                patch.object(bpapps, "launch_argv") as launched, \
                patch.object(bpapps.shutil, "which", return_value="/usr/bin/hyprctl"), \
                patch.object(bpapps.subprocess, "check_output", side_effect=error,
                             return_value=json.dumps(clients).encode()), \
                patch.object(bpapps.subprocess, "run") as run:
            status = bpapps.main(["launch", "--label", "Slack", "--url", URL])
        return status, launched.call_count, [c.args[0][-1] for c in run.call_args_list]

    def test_raises_the_latest_matching_window(self):
        clients = [client("0x1", "ardia"), client("0x2", recent=-1), client("0x3", recent=5),
                   client("0x4", recent=2), client("0x5", mapped=False)]
        self.assertEqual(self.launch(clients), (0, 1, ['hl.dsp.focus({window="address:0x4"})']))

    def test_leaves_other_windows_alone(self):
        self.assertEqual(self.launch([client("0x1", "ardia")]), (0, 1, []))

    def test_still_succeeds_without_hyprland(self):
        self.assertEqual(self.launch([client("0x1")], env={"HYPRLAND_INSTANCE_SIGNATURE": ""}), (0, 1, []))
        self.assertEqual(self.launch([], error=subprocess.TimeoutExpired("hyprctl", 2)), (0, 1, []))


if __name__ == "__main__":
    unittest.main()
