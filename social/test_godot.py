"""Run against a temporary loopback server with two disposable invitations."""
import os
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from urllib.request import urlopen

base = Path(__file__).resolve().parent.parent
godot = os.getenv("FORGE_GODOT_PATH", str(base / ".tools/godot/Godot_v4.7.2-stable_win64_console.exe"))
with tempfile.TemporaryDirectory(dir=base / "artifacts") as folder:
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        port = str(listener.getsockname()[1])
    env = dict(os.environ, FORGE_SOCIAL_DATA=folder, PORT=port, BIND="127.0.0.1")
    command = [sys.executable, str(base / "social/server.py")]
    codes = [subprocess.check_output(command + ["invite"], env=env, text=True).strip() for _ in range(2)]
    child = subprocess.Popen(command + ["serve"], env=env)
    try:
        for _ in range(40):
            try:
                with urlopen("http://127.0.0.1:" + port + "/health", timeout=1):
                    break
            except OSError:
                time.sleep(0.1)
        result = subprocess.run([godot, "--headless", "--path", str(base / "client-godot"),
                                 "--script", "res://tests/SocialChecks.gd", "--", port, *codes],
                                capture_output=True, text=True, timeout=40)
        print(result.stdout, result.stderr)
        if result.returncode or "ERROR:" in result.stderr or "PASS:" not in result.stdout:
            sys.exit(1)
    finally:
        child.terminate()
        child.wait(timeout=10)
