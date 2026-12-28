#!/usr/bin/env python3
"""Smoke check on a booted simulator: install, launch, screenshot.

The mock Reloc server runs in-process so it stays alive for the whole capture.
"""

import argparse
import os
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mock_reloc_server import reset_state, serve_in_thread  # noqa: E402

APP_PATH = "build/Build/Products/Debug-iphonesimulator/Reloc.app"


def run(cmd, env=None, check=False):
    print("[smoke] " + " ".join(cmd), flush=True)
    return subprocess.run(cmd, env=env, check=check)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--udid", required=True, help="Booted simulator UDID")
    parser.add_argument("--port", type=int, default=8464)
    args = parser.parse_args()

    if not os.path.isdir(APP_PATH):
        print(f"[smoke] {APP_PATH} not found, skipping", flush=True)
        return 0

    reset_state()
    server = serve_in_thread("127.0.0.1", args.port)
    base = f"http://127.0.0.1:{args.port}"
    try:
        with urllib.request.urlopen(base + "/healthz", timeout=2):
            pass

        # Seed a saved location so the screenshot shows the connected live state.
        seed = base + "/reloc-settings/save?lon=-73.9857&lat=40.758&acc=25&randomRadius=0"
        urllib.request.urlopen(seed, timeout=3).read()

        run(["xcrun", "simctl", "install", args.udid, APP_PATH])

        env = dict(os.environ)
        env["SIMCTL_CHILD_RELOC_SERVER_ADDRESS"] = f"127.0.0.1:{args.port}"
        env["SIMCTL_CHILD_RELOC_RESET_STATE"] = "1"
        run(["xcrun", "simctl", "launch", args.udid, "com.chasewyrick.reloc"], env=env)

        time.sleep(9)
        os.makedirs("build/screenshots", exist_ok=True)
        run(["xcrun", "simctl", "io", args.udid, "screenshot", "build/screenshots/home.png"])
        print("[smoke] saved build/screenshots/home.png", flush=True)
    finally:
        server.shutdown()
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
