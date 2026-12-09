#!/usr/bin/env python3
"""统一网关 Socket 服务：静态面板 + mihomo API 转发 + 现有配置导入。"""

import json
import os
import re
import urllib.error
import urllib.parse
import urllib.request
from http.server import SimpleHTTPRequestHandler
from socketserver import ThreadingMixIn, UnixStreamServer

PREFIX = os.environ.get("GATEWAY_PREFIX", "/app/skyward")
WWW_DIR = os.environ["WWW_DIR"]
SOCKET_PATH = os.environ["SOCKET_PATH"]
PKGVAR = os.environ.get("TRIM_PKGVAR", "")
UPSTREAM = "http://127.0.0.1:19092"
SOURCE_CONFIG = "/home/liyang/.config/mihomo/config.yaml"
ALLOWED_SEGMENTS = {"proxies", "connections", "rules", "configs", "version"}

JSON = "application/json; charset=utf-8"


def process_alive(name):
    try:
        with open(os.path.join(PKGVAR, name), encoding="utf-8") as handle:
            pid = int(handle.read().strip())
        os.kill(pid, 0)
        return True
    except (OSError, ValueError):
        return False


def upstream(method, sub_path, body=b"", content_type=""):
    url = UPSTREAM + "/" + sub_path.lstrip("/")
    headers = {"Content-Type": content_type} if content_type else {}
    request = urllib.request.Request(
        url, data=body if method != "GET" else None, headers=headers, method=method
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            return response.status, response.read(), response.headers.get("Content-Type", JSON)
    except urllib.error.HTTPError as error:
        return error.code, error.read(), error.headers.get("Content-Type", JSON)
    except urllib.error.URLError as error:
        message = json.dumps({"error": str(error.reason)}).encode("utf-8")
        return 502, message, JSON


def import_config():
    with open(SOURCE_CONFIG, encoding="utf-8") as handle:
        text = handle.read()

    if re.search(r"(?m)^mixed-port:", text):
        text = re.sub(r"(?m)^mixed-port:.*$", "mixed-port: 7892", text, count=1)
    else:
        text = "mixed-port: 7892\n" + text
    text = re.sub(r"(?m)^port:.*$", "port: 0", text, count=1)
    text = re.sub(r"(?m)^socks-port:.*$", "socks-port: 0", text, count=1)
    text = re.sub(r"(?m)^allow-lan:.*$", "allow-lan: false", text, count=1)
    text = re.sub(r"(?m)^bind-address:.*$", "bind-address: 127.0.0.1", text, count=1)
    text = re.sub(
        r"(?m)^external-controller:.*$",
        "external-controller: 127.0.0.1:19092",
        text,
        count=1,
    )

    destination = os.path.join(PKGVAR, "config.yaml")
    with open(destination, "w", encoding="utf-8") as handle:
        handle.write(text)

    return upstream(
        "PUT",
        "configs",
        json.dumps({"path": destination}).encode("utf-8"),
        "application/json",
    )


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

    def send_json(self, status, body, content_type=JSON):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def body_bytes(self):
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        return self.rfile.read(length) if length > 0 else b""

    def proxy(self, method):
        split = urllib.parse.urlsplit(self.path)
        sub_path = split.path[len(PREFIX) + len("/mihomo/"):]
        if sub_path.split("/")[0] not in ALLOWED_SEGMENTS:
            return self.send_json(403, json.dumps({"error": "forbidden"}).encode())
        if split.query:
            sub_path += "?" + split.query
        body = self.body_bytes() if method != "GET" else b""
        status, payload, content_type = upstream(method, sub_path, body)
        return self.send_json(status, payload, content_type)

    def do_GET(self):
        path = urllib.parse.urlsplit(self.path).path
        if path == PREFIX + "/api/status":
            return self.send_json(
                200, json.dumps({"core": process_alive("core.pid")}).encode()
            )
        if path.startswith(PREFIX + "/mihomo/"):
            return self.proxy("GET")
        super().do_GET()

    def do_POST(self):
        path = urllib.parse.urlsplit(self.path).path
        if path == PREFIX + "/api/import":
            if self.headers.get("X-Trim-Isadmin") != "true":
                return self.send_json(403, json.dumps({"error": "admin only"}).encode())
            try:
                status, payload, content_type = import_config()
            except OSError as error:
                payload = json.dumps({"error": str(error)}).encode()
                return self.send_json(500, payload)
            return self.send_json(status, payload, content_type)
        if path.startswith(PREFIX + "/mihomo/"):
            return self.proxy("POST")
        self.send_json(405, json.dumps({"error": "method not allowed"}).encode())

    def do_PUT(self):
        if urllib.parse.urlsplit(self.path).path.startswith(PREFIX + "/mihomo/"):
            return self.proxy("PUT")
        self.send_json(405, json.dumps({"error": "method not allowed"}).encode())

    def do_DELETE(self):
        if urllib.parse.urlsplit(self.path).path.startswith(PREFIX + "/mihomo/"):
            return self.proxy("DELETE")
        self.send_json(405, json.dumps({"error": "method not allowed"}).encode())


class Server(ThreadingMixIn, UnixStreamServer):
    daemon_threads = True


if os.path.exists(SOCKET_PATH):
    os.unlink(SOCKET_PATH)

with Server(SOCKET_PATH, Handler) as httpd:
    os.chmod(SOCKET_PATH, 0o666)
    httpd.serve_forever()
