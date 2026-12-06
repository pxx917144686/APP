#!/usr/bin/env python3
import http.server, urllib.request, json, pathlib, datetime, sys

DEVICE = json.loads((pathlib.Path(__file__).parent / "oracle-libs" / "device.json").read_text())

class Relay(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path != "/relay":
            self.send_error(404); return
        target = self.headers.get("X-Relay-URL")
        if not target:
            self.send_error(400, "missing X-Relay-URL"); return
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length)
        req = urllib.request.Request(target, data=body, method="POST")
        for key in ("User-Agent", "Content-Type", "Connection", "X-Mme-Device-Id",
                    "X-MMe-Client-Info", "X-Apple-I-MD-LU", "X-Apple-Client-App-Name",
                    "X-Apple-I-Client-Time"):
            val = self.headers.get(key)
            if val: req.add_header(key, val)
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                upstream = resp.read()
                status = resp.status
        except urllib.error.HTTPError as e:
            upstream = e.read()
            status = e.code
        except Exception as e:
            self.send_error(502, str(e)); return
        self.send_response(200)
        self.send_header("X-Upstream-Status", str(status))
        self.send_header("Content-Length", str(len(upstream)))
        self.end_headers()
        self.wfile.write(upstream)
        print(f"[relay] {target} → {status} ({len(upstream)}B)", flush=True)

    def log_message(self, *a): pass

if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8899
    print(f"ADI 中继监听 0.0.0.0:{port}（转发至 Apple，设备身份: {DEVICE['UUID'][:8]}…）", flush=True)
    http.server.ThreadingHTTPServer(("0.0.0.0", port), Relay).serve_forever()
