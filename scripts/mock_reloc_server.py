#!/usr/bin/env python3
"""In-memory stand-in for the Reloc2 settings API, used by CI tests.

Implements the same contract as Reloc2's /reloc-settings/save endpoint:
  GET /healthz
  GET /reloc-settings/save?action=query
  GET /reloc-settings/save?action=clear
  GET /reloc-settings/save?lon=..&lat=..&acc=..&randomRadius=..

Run locally:
  python3 scripts/mock_reloc_server.py --port 8464
"""

import argparse
import json
import threading
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

STATE_LOCK = threading.Lock()
STATE = {"location": None}


def _as_float(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def _first(query, *names):
    for name in names:
        values = query.get(name)
        if values:
            return values[0]
    return None


class MockRelocHandler(BaseHTTPRequestHandler):
    server_version = "MockReloc/1.0"

    def log_message(self, fmt, *args):
        print("[mock-reloc] " + (fmt % args), flush=True)

    def _send_json(self, payload, status=200):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()

    def do_GET(self):
        parsed = urlparse(self.path)
        query = parse_qs(parsed.query)

        if parsed.path == "/healthz":
            body = b"ok\n"
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return

        if parsed.path != "/reloc-settings/save":
            self.send_error(404, "Not Found")
            return

        action = _first(query, "action") or "save"

        with STATE_LOCK:
            if action == "query":
                location = STATE["location"]
                if not location:
                    self._send_json({"success": False, "error": "no saved coordinate"})
                    return
                self._send_json(dict(location, success=True))
                return

            if action == "clear":
                STATE["location"] = None
                self._send_json({"success": True})
                return

            lon = _as_float(_first(query, "lon", "longitude"))
            lat = _as_float(_first(query, "lat", "latitude"))
            if lon is None or lat is None or not (-90 <= lat <= 90) or not (-180 <= lon <= 180):
                self._send_json({"success": False, "error": "missing or invalid lon/lat"})
                return

            acc_raw = _as_float(_first(query, "acc", "accuracy"))
            acc = int(acc_raw) if acc_raw is not None and acc_raw > 0 else 25

            radius_raw = _as_float(_first(query, "randomRadius"))
            radius = radius_raw if radius_raw is not None and radius_raw >= 0 else 0

            now = datetime.now(timezone(timedelta(hours=8)))
            updated = now.strftime("%Y-%m-%dT%H:%M:%S.") + f"{now.microsecond // 1000:03d}+08:00"
            STATE["location"] = {
                "longitude": lon,
                "latitude": lat,
                "accuracy": acc,
                "randomRadius": radius,
                "updatedAt": updated,
            }
            self._send_json({
                "success": True,
                "longitude": lon,
                "latitude": lat,
                "accuracy": acc,
                "randomRadius": radius,
            })


def create_server(host="127.0.0.1", port=8464):
    """Create (bind) the mock HTTP server without starting to serve yet."""
    return ThreadingHTTPServer((host, port), MockRelocHandler)


def serve_in_thread(host="127.0.0.1", port=8464):
    """Start the mock server in a daemon thread (used by the CI wrappers)."""
    server = create_server(host, port)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def reset_state():
    with STATE_LOCK:
        STATE["location"] = None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8464)
    args = parser.parse_args()

    server = create_server(args.host, args.port)
    print(f"[mock-reloc] listening on http://{args.host}:{args.port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
