"""Serve a notice instead of Honcho when its configuration is wrong. /health answers 200
so the deploy settles; everything else gets 503 with the message."""
import html
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import socket

MSG = sys.argv[1] if len(sys.argv) > 1 else "Honcho is not configured."
PAGE = f"""<!doctype html><meta charset=utf-8><title>Honcho needs a setting</title>
<style>body{{font:16px/1.5 system-ui,sans-serif;max-width:40rem;margin:4rem auto;padding:0 1rem;color:#222}}
code{{background:#f2f2f2;padding:0 .2em}}</style>
<h1>Honcho isn't running yet</h1><p>{html.escape(MSG)}</p>
<p>Open the <b>Honcho</b> service in Railway, go to <b>Variables</b>, fix the value and redeploy
(redeploy the <b>Deriver</b> too). The deploy logs say the same.</p>"""


class H(BaseHTTPRequestHandler):
    def _send(self, code, body, ctype):
        b = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(b)

    def do_GET(self):
        if self.path.split("?")[0] == "/health":
            return self._send(200, json.dumps({"status": "needs configuration", "detail": MSG}), "application/json")
        if "application/json" in (self.headers.get("Accept") or "") or self.path.startswith("/v3"):
            return self._send(503, json.dumps({"detail": MSG}), "application/json")
        self._send(503, PAGE, "text/html; charset=utf-8")

    do_POST = do_PUT = do_DELETE = do_PATCH = do_HEAD = do_GET

    def log_message(self, *a):
        pass


class Server(ThreadingHTTPServer):
    address_family = socket.AF_INET6

    def server_bind(self):
        self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        super().server_bind()


print(f"==> Notice page on port {os.environ.get('PORT', '8000')}", flush=True)
Server(("::", int(os.environ.get("PORT", "8000"))), H).serve_forever()
