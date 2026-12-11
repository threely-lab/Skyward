import http.client
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer


ROOT = Path(__file__).resolve().parent.parent
REQUESTS = []


class Upstream(BaseHTTPRequestHandler):
    def do_PATCH(self):
        payload = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        REQUESTS.append((self.path, self.headers.get("Content-Type"), json.loads(payload)))
        if json.loads(payload).get("mode") == "invalid":
            body = b'{"message":"invalid mode"}'
            self.send_response(400)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_response(204)
            self.end_headers()

    def log_message(self, *args):
        pass


class UnixConnection(http.client.HTTPConnection):
    def __init__(self, path):
        super().__init__("localhost", timeout=3)
        self.path = path

    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(self.timeout)
        self.sock.connect(self.path)


class GatewayChecks(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.directory = tempfile.TemporaryDirectory(prefix="skyward-fnos-")
        cls.addClassCleanup(cls.directory.cleanup)
        cls.socket_path = os.path.join(cls.directory.name, "app.sock")
        cls.upstream = HTTPServer(("127.0.0.1", 0), Upstream)
        cls.addClassCleanup(cls.upstream.server_close)
        threading.Thread(target=cls.upstream.serve_forever, daemon=True).start()
        cls.addClassCleanup(cls.upstream.shutdown)
        server_script = Path(cls.directory.name) / "server.py"
        source = (ROOT / "fnos/app/server.py").read_text(encoding="utf-8")
        source = source.replace(
            'UPSTREAM = "http://127.0.0.1:19092"',
            f'UPSTREAM = "http://127.0.0.1:{cls.upstream.server_port}"',
        )
        server_script.write_text(source, encoding="utf-8")
        environment = dict(os.environ, WWW_DIR=str(ROOT / "fnos/app/www"),
                           SOCKET_PATH=cls.socket_path, TRIM_PKGVAR=cls.directory.name,
                           GATEWAY_PREFIX="/app/skyward", NO_PROXY="127.0.0.1,localhost")
        cls.process = subprocess.Popen([sys.executable, str(server_script)], env=environment)
        cls.addClassCleanup(cls.stop_gateway)
        deadline = time.monotonic() + 10
        while not os.path.exists(cls.socket_path):
            if cls.process.poll() is not None:
                raise RuntimeError("Gateway exited before creating its socket")
            if time.monotonic() > deadline:
                raise RuntimeError("Gateway did not create its socket")
            time.sleep(0.05)

    @classmethod
    def stop_gateway(cls):
        cls.process.terminate()
        try:
            cls.process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            cls.process.kill()
            cls.process.wait(timeout=5)

    def request(self, method, path, body=None):
        connection = UnixConnection(self.socket_path)
        self.addCleanup(connection.close)
        connection.request(method, "/app/skyward" + path,
                           body=json.dumps(body) if body is not None else None,
                           headers={"Content-Type": "application/json"})
        response = connection.getresponse()
        return response.status, response.read()

    def test_patch_forwards_mode_and_content_type(self):
        status, body = self.request("PATCH", "/mihomo/configs", {"mode": "global"})
        self.assertEqual((status, body), (204, b""))
        self.assertEqual(REQUESTS[-1], ("/configs", "application/json", {"mode": "global"}))

    def test_patch_preserves_core_error(self):
        status, body = self.request("PATCH", "/mihomo/configs", {"mode": "invalid"})
        self.assertEqual(status, 400)
        self.assertEqual(json.loads(body), {"message": "invalid mode"})

    def test_patch_is_limited_to_configs(self):
        count = len(REQUESTS)
        status, _ = self.request("PATCH", "/mihomo/proxies", {"mode": "global"})
        self.assertEqual(status, 405)
        self.assertEqual(len(REQUESTS), count)


if __name__ == "__main__":
    unittest.main(verbosity=2)
