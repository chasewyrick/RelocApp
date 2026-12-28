#!/usr/bin/env python3
"""CI wrapper: runs the mock Reloc server in-process and executes xcodebuild test.

Keeping the mock server in the same Python process as xcodebuild avoids any
runner process-cleanup issues with backgrounded shells.
"""

import argparse
import os
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mock_reloc_server import reset_state, serve_in_thread  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--udid", required=True, help="Booted simulator UDID")
    parser.add_argument("--port", type=int, default=8464)
    parser.add_argument("--result-bundle", default="build/TestResults.xcresult")
    args = parser.parse_args()

    reset_state()
    server = serve_in_thread("127.0.0.1", args.port)
    base = f"http://127.0.0.1:{args.port}"
    try:
        for _ in range(40):
            try:
                with urllib.request.urlopen(base + "/healthz", timeout=1) as response:
                    if response.status == 200:
                        break
            except Exception:
                time.sleep(0.2)
        else:
            print("[ci] mock Reloc server did not start", flush=True)
            return 1
        print(f"[ci] mock Reloc server ready on {base}", flush=True)

        cmd = [
            "xcodebuild",
            "test",
            "-project",
            "Reloc.xcodeproj",
            "-scheme",
            "Reloc",
            "-destination",
            f"platform=iOS Simulator,id={args.udid}",
            "-derivedDataPath",
            "build",
            "-resultBundlePath",
            args.result_bundle,
            "-parallel-testing-enabled",
            "NO",
        ]
        print("[ci] " + " ".join(cmd), flush=True)
        result = subprocess.run(cmd, check=False)
        print(f"[ci] xcodebuild exited with {result.returncode}", flush=True)
        return result.returncode
    finally:
        server.shutdown()
        server.server_close()


if __name__ == "__main__":
    sys.exit(main())
