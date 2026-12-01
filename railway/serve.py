"""Run the Honcho API on one dual-stack socket. `fastapi run --host ::` goes through
asyncio, which makes IPv6 sockets IPv6-only, and Railway's healthcheck and edge reach the
container over IPv4 too (the deploy never went healthy that way); `--host 0.0.0.0` would
drop the IPv6 private network. A socket with IPV6_V6ONLY off takes both."""
import os
import socket
import sys

sys.path.insert(0, "/app")  # this script lives in /app/railway; Honcho's package is /app/src

import uvicorn

port = int(os.environ.get("PORT", "8000"))
sock = socket.socket(socket.AF_INET6, socket.SOCK_STREAM)
sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
sock.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
sock.bind(("::", port))
config = uvicorn.Config("src.main:app", proxy_headers=True, forwarded_allow_ips="*")
uvicorn.Server(config).run(sockets=[sock])
