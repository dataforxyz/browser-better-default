"""Exercise the native protocol with a temporary picker on PATH."""

import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import time

HOST = Path(__file__).resolve().parents[1] / "bin/browser-picker-host"
HEADER = struct.Struct("=I")


def request(data, env):
    result = subprocess.run([HOST], input=data, capture_output=True, env=env, check=True)
    length = HEADER.unpack_from(result.stdout)[0]
    body = result.stdout[HEADER.size:]
    assert len(body) == length
    return json.loads(body)


def frame(message):
    body = json.dumps(message).encode()
    return HEADER.pack(len(body)) + body


with tempfile.TemporaryDirectory() as temp:
    picker = Path(temp) / "browser-picker"
    # Starting this file succeeds only while its interpreter exists.
    picker.write_text("#!/bin/sh\ncat >/dev/null\n")
    picker.chmod(0o700)
    env = {**os.environ, "PATH": f"{temp}:/usr/bin:/bin"}
    url = "https://example.test/path"
    for data in (
        frame({"url": "mailto:user@example.test"}),
        frame({"url": url, "act": False}),
        frame([url]),
        HEADER.pack(2**32 - 1),
        HEADER.pack(50) + b"{}",
    ):
        assert request(data, env) == {"ok": False}

    # The URL reaches the picker on stdin, never in its arguments.
    seen = Path(temp) / "seen"
    picker.write_text(
        f"#!/bin/sh\nprintf '%s\\n' \"$@\" > '{seen}.args'\ncat > '{seen}.tmp'\nmv '{seen}.tmp' '{seen}.stdin'\n"
    )
    secret = "https://example.test/path?token=private#fragment"
    assert request(frame({"url": secret}), env) == {"ok": True}
    for _ in range(100):
        if Path(f"{seen}.stdin").exists():
            break
        time.sleep(0.05)
    assert Path(f"{seen}.stdin").read_text() == secret + "\n"
    assert Path(f"{seen}.args").read_text() == "--url-stdin\n"

    picker.write_text("#!/nonexistent/browser-picker-interpreter\n")
    assert request(frame({"url": url}), env) == {"ok": False}
