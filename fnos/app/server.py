#!/usr/bin/env python3
"""通过统一网关的 Unix Socket 提供 Skyward 面板与状态接口。"""

import json
import os
from http.server import SimpleHTTPRequestHandler
from socketserver import ThreadingMixIn, UnixStreamServer

PREFIX = os.environ.get("GATEWAY_PREFIX", "/app/skyward")
WWW_DIR = os.environ["WWW_DIR"]
SOCKET_PATH = os.environ["SOCKET_PATH"]
PKGVAR = os.environ.get("TRIM_PKGVAR", "")


def process_alive(name):
    try:
        with open(os.path.join(PKGVAR, name), encoding="utf-8") as handle:
            pid = int(handle.read().strip())
        os.kill(pid, 0)
        return True
    except (OSError, ValueError):
        return False


class Handler(SimpleHTTPRequestHandler):
    def address_string(self):
        # UnixStreamServer 的 client_address 是空字符串，默认的 [0] 会越界。
        return "unix"

    def translate_path(self, path):
        path = path.split("?", 1)[0].split("#", 1)[0]
        if path.startswith(PREFIX):
            path = path[len(PREFIX):] or "/"
        if path.endswith("/"):
            path += "index.html"
        rel = os.path.normpath(path.lstrip("/"))
        if rel == "." or rel.startswith(".."):
            rel = "index.html"
        return os.path.join(WWW_DIR, rel)

    def do_GET(self):
        if self.path.split("?", 1)[0] == PREFIX + "/api/status":
            body = json.dumps({"core": process_alive("core.pid")}).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().do_GET()


class Server(ThreadingMixIn, UnixStreamServer):
    daemon_threads = True


if os.path.exists(SOCKET_PATH):
    os.unlink(SOCKET_PATH)

with Server(SOCKET_PATH, Handler) as httpd:
    os.chmod(SOCKET_PATH, 0o666)
    httpd.serve_forever()
