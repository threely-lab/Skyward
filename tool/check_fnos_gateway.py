import http.client
import grp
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
import yaml
from http.server import BaseHTTPRequestHandler, HTTPServer


ROOT = Path(__file__).resolve().parent.parent
REQUESTS = []
REJECT_RELOAD = False


class Upstream(BaseHTTPRequestHandler):
    def do_GET(self):
        REQUESTS.append((self.path, self.headers.get("Authorization"), None))
        body = b'{"mode":"rule","secret":"test-controller-secret"}'
        if self.path.startswith('/feed'):
            body = b'rules: ["MATCH,DIRECT"]\nmode: global\n'
        if self.path == '/script.js':
            body = b'function main(config) { return config; }'
        if self.path == '/large.js':
            body = b'x' * (256 * 1024 + 1)
        self.send_response(200)
        self.send_header('Subscription-Userinfo', 'upload=10; download=20; total=100; expire=1800000000')
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_PUT(self):
        payload = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        if self.path == '/configs?force=true' and REJECT_RELOAD:
            self.send_error(400, 'reload rejected')
            return
        if self.path == '/configs?force=true' and 'INVALID' in Path(json.loads(payload)['path']).read_text():
            self.send_error(400)
            return
        REQUESTS.append((self.path, self.headers.get("Authorization"),
                         self.headers.get("Content-Type"), json.loads(payload)))
        self.send_response(204)
        self.end_headers()

    def do_PATCH(self):
        payload = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        REQUESTS.append((self.path, self.headers.get("Authorization"),
                         self.headers.get("Content-Type"), json.loads(payload)))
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
        (Path(cls.directory.name) / 'policy_worker.py').write_bytes(
            (ROOT / 'fnos/app/policy_worker.py').read_bytes())
        (Path(cls.directory.name) / "config_utils.py").write_text(
            (ROOT / "fnos/app/config_utils.py").read_text(encoding="utf-8"),
            encoding="utf-8",
        )
        cls.secret_path = Path(cls.directory.name) / "controller.secret"
        cls.secret_path.write_text("test-controller-secret", encoding="utf-8")
        environment = dict(os.environ, WWW_DIR=str(ROOT / "fnos/app/www"),
                           SOCKET_PATH=cls.socket_path, TRIM_PKGVAR=cls.directory.name,
                           CORE_SECRET_FILE=str(cls.secret_path),
                           SOCKET_GROUP=grp.getgrgid(os.getgid()).gr_name,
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
        if os.stat(cls.socket_path).st_mode & 0o777 != 0o660:
            raise RuntimeError("Gateway socket permissions are not restricted")

    @classmethod
    def stop_gateway(cls):
        cls.process.terminate()
        try:
            cls.process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            cls.process.kill()
            cls.process.wait(timeout=5)

    def request(self, method, path, body=None, admin=False):
        connection = UnixConnection(self.socket_path)
        self.addCleanup(connection.close)
        headers = {"Content-Type": "application/json"}
        if admin:
            headers["X-Trim-Isadmin"] = "true"
        connection.request(method, "/app/skyward" + path,
                           body=json.dumps(body) if body is not None else None,
                           headers=headers)
        response = connection.getresponse()
        return response.status, response.read()

    def test_dashboard_upgrade(self):
        config = json.loads((ROOT / "fnos/app/ui/config").read_text())
        entry = config[".url"]["skyward.Application"]["url"]
        self.assertNotEqual(entry, "/app/skyward")
        for path in (entry, "/app/skyward", "/app/skyward/"):
            connection = UnixConnection(self.socket_path)
            self.addCleanup(connection.close)
            connection.request("GET", path, headers={"If-Modified-Since": "Thu, 01 Jan 2099 00:00:00 GMT"})
            response = connection.getresponse()
            self.assertEqual(response.status, 200)
            self.assertEqual(response.getheader("Cache-Control"), "no-store")
            self.assertIn(b'data-page="home"', response.read())

    def test_patch_forwards_mode_and_content_type(self):
        self.addCleanup((Path(self.directory.name) / 'proxy.mode').unlink, missing_ok=True)
        status, body = self.request("PATCH", "/mihomo/configs", {"mode": "global"}, admin=True)
        self.assertEqual((status, body), (204, b""))
        self.assertEqual(
            REQUESTS[-1],
            ("/configs", "Bearer test-controller-secret", "application/json", {"mode": "global"}),
        )
        self.assertEqual(self.request('PATCH', '/mihomo/configs', {'mode': 'rule'}, admin=True)[0], 204)
        feed = f'http://127.0.0.1:{self.upstream.server_port}/feed'
        self.assertEqual(self.request('POST', '/api/subscription', {'url': feed}, admin=True)[0], 204)
        self.assertEqual(self.request('POST', '/api/tun', {'enable': True}, admin=True)[0], 204)
        self.assertEqual(yaml.safe_load((Path(self.directory.name) / 'config.yaml').read_text())['mode'], 'rule')

    def test_patch_preserves_core_error(self):
        status, body = self.request("PATCH", "/mihomo/configs", {"mode": "invalid"}, admin=True)
        self.assertEqual(status, 400)
        self.assertEqual(json.loads(body), {"message": "invalid mode"})

    def test_controller_and_config_changes_require_admin(self):
        for action in ('start', 'stop'):
            self.assertEqual(self.request('POST', '/api/core/' + action)[0], 403)
        count = len(REQUESTS)
        status, _ = self.request("PATCH", "/mihomo/configs", {"mode": "global"})
        self.assertEqual(status, 403)
        status, _ = self.request("PUT", "/mihomo/configs", {"mode": "global"})
        self.assertEqual(status, 403)
        self.assertEqual(len(REQUESTS), count)

    def test_controller_secret_is_not_returned_by_configs_api(self):
        status, body = self.request("GET", "/mihomo/configs")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), {"mode": "rule"})
        self.assertEqual(REQUESTS[-1][1], "Bearer test-controller-secret")

    def test_config_is_prepared_for_host_tun_without_exposing_secret(self):
        status, _ = self.request(
            "POST",
            "/api/config",
            {
                "mode": "rule",
                "external-controller": "0.0.0.0:9090",
                "iptables": {"enable": True},
                "listeners": [{"name": "unsafe", "type": "mixed", "port": 1}],
                "ntp": {"write-to-system": True},
                "tun": {
                    "enable": False,
                    "route-address": ["10.10.10.0/24"],
                    "route-exclude-address": ["0.0.0.0/0"],
                    "iproute2-table-index": 100,
                    "iproute2-rule-index": 100,
                    "include-uid": [1000],
                    "exclude-interface": ["eth0"],
                },
            },
            admin=True,
        )
        self.assertEqual(status, 204)
        path, authorization, content_type, payload = REQUESTS[-1]
        self.assertEqual(path, "/configs?force=true")
        self.assertEqual(authorization, "Bearer test-controller-secret")
        self.assertEqual(content_type, "application/json")
        with open(payload["path"], encoding="utf-8") as handle:
            config = yaml.safe_load(handle)
        self.assertEqual(config["mixed-port"], 7892)
        self.assertTrue(config["ipv6"])
        self.assertEqual(config["external-controller"], "127.0.0.1:19092")
        self.assertEqual(config["secret"], "test-controller-secret")
        self.assertTrue(config["tun"]["enable"])
        self.assertEqual(config["tun"]["stack"], "gvisor")
        self.assertEqual(config["tun"]["dns-mode"], "disabled")
        self.assertNotIn("route-address", config["tun"])
        self.assertNotIn("iproute2-table-index", config["tun"])
        self.assertNotIn("iproute2-rule-index", config["tun"])
        self.assertNotIn("include-uid", config["tun"])
        self.assertNotIn("exclude-interface", config["tun"])
        self.assertEqual(config["tun"]["include-interface"], ["lo"])
        self.assertNotIn("iptables", config)
        self.assertNotIn("listeners", config)
        self.assertFalse(config["ntp"]["write-to-system"])
        self.assertEqual(
            config["tun"]["route-exclude-address"],
            [
                "10.0.0.0/8",
                "127.0.0.0/8",
                "169.254.0.0/16",
                "172.16.0.0/12",
                "192.168.0.0/16",
                "224.0.0.0/4",
                "::1/128",
                "fc00::/7",
                "fe80::/10",
                "ff00::/8",
                "0.0.0.0/0",
            ],
        )
        status, body = self.request("GET", "/api/config")
        self.assertEqual(status, 200)
        self.assertNotIn(b"test-controller-secret", body)

    def test_script_download(self):
        endpoint = '/api/script/download'
        url = f'http://127.0.0.1:{self.upstream.server_port}/script.js'
        self.assertEqual(self.request('POST', endpoint, {'url': url})[0], 403)
        status, body = self.request('POST', endpoint, {'url': url}, admin=True)
        self.assertEqual(status, 200)
        script = json.loads(body)
        self.assertEqual(script['url'], url)
        self.assertEqual(script['name'], 'script')
        self.assertIn('function main', script['source'])
        self.assertGreater(script['updated'], 0)
        for bad in ('file:///etc/passwd', 'ftp://example.com/test.js', url.replace('script.js', 'large.js')):
            self.assertEqual(self.request('POST', endpoint, {'url': bad}, admin=True)[0], 400)

    def test_subscription_script(self):
        url = f'http://127.0.0.1:{self.upstream.server_port}/feed'
        endpoint = '/api/subscription'
        script = {'enabled': True, 'source': '''function main(config) {
          config['proxy-groups'] = [{name:'视频',type:'select',proxies:['DIRECT']}];
          config.rules.unshift('DOMAIN-SUFFIX,example.com,视频');
          return config;
        }'''}
        payload = {'url': url, 'script': script}
        script['name'] = 'skyward'
        script['scripts'] = [{'name': 'skyward', 'source': script['source']},
                             {'name': '备用脚本', 'source': 'function main(config){return config}'}]
        def post(suffix, body):
            return self.request('POST', endpoint + suffix, body, admin=True)[0]
        config = Path(self.directory.name) / 'config.yaml'
        self.assertEqual(self.request('POST', endpoint + '/script', payload)[0], 403)
        self.assertEqual(post('', {'url': url}), 204)
        self.assertEqual(json.loads(self.request('GET', '/api/status')[1])['info']['total'], 100)
        self.assertEqual(self.request('POST', '/api/tun', {'enable': False}, admin=True)[0], 204)
        self.assertEqual(post('/script', payload), 204)
        self.assertEqual(post('/refresh', {}), 204)
        original = config.read_text()
        self.assertFalse(yaml.safe_load(original)['tun']['enable'])
        self.assertEqual(yaml.safe_load(original)['rules'], [
            'DST-PORT,3478,REJECT', 'DST-PORT,5349,REJECT', 'DST-PORT,19302,REJECT',
            'DOMAIN-KEYWORD,stun,REJECT', 'DOMAIN-SUFFIX,example.com,视频', 'MATCH,DIRECT',
        ])
        self.assertEqual(yaml.safe_load(original)['mode'], 'rule')
        for bad in ['function main(', 'while(true){}', 'function main(){return []}',
                    'function main(){return {rules:["INVALID"]}}']:
            self.assertEqual(post('/script', {'url': url, 'script': {'enabled': True, 'source': bad}}), 400)
            self.assertEqual(config.read_text(), original)
        self.assertEqual(post('', {'url': url + '2'}), 204)
        self.assertEqual(post('/script', payload), 400)
        self.assertEqual(yaml.safe_load(config.read_text())['rules'], [
            'DST-PORT,3478,REJECT', 'DST-PORT,5349,REJECT', 'DST-PORT,19302,REJECT',
            'DOMAIN-KEYWORD,stun,REJECT', 'MATCH,DIRECT',
        ])
        self.assertEqual(post('', {'url': url}), 204)
        self.assertEqual(config.read_text(), original)
        script['enabled'] = False
        self.assertEqual(post('/script', payload), 204)
        self.assertEqual(yaml.safe_load(config.read_text())['mode'], 'global')
        self.assertEqual(json.loads(self.request('GET', '/api/status', admin=True)[1])['script'], script)
        self.assertNotIn('script', json.loads(self.request('GET', '/api/status')[1]))

    def test_network_settings_persist_apply_and_rollback(self):
        global REJECT_RELOAD
        url = f'http://127.0.0.1:{self.upstream.server_port}/feed'
        self.assertEqual(self.request('POST', '/api/subscription', {'url': url}, admin=True)[0], 204)
        defaults = json.loads(self.request('GET', '/api/network')[1])
        self.assertTrue(defaults['tunEnabled'])
        defaults.pop('tunEnabled')
        settings = {
            'bypassDomain': ['*.example.org', 'example.net'],
            'tunEnabled': True,
            'bypassPrivateRoute': False,
            'stack': 'system',
            'interfaceNameMode': 'custom',
            'interfaceName': 'eth0',
            'tunOverride': {
                'mtu': 1400,
                'udp-timeout': 45,
                'route-address': ['10.20.0.0/16'],
                'include-uid': [0, 1234],
                'exclude-src-port': [3478, 5349],
                'exclude-dst-port': [19302],
            },
        }
        self.assertEqual(self.request('POST', '/api/network', settings)[0], 403)
        status, body = self.request('POST', '/api/network', settings, admin=True)
        self.assertEqual((status, body), (204, b''))
        persisted = {**defaults, **{key: value for key, value in settings.items() if key != 'tunEnabled'}}
        persisted['bypassDomain'] = ['example.org', 'example.net']
        self.assertEqual(json.loads((Path(self.directory.name) / 'network.json').read_text()), persisted)
        config = yaml.safe_load((Path(self.directory.name) / 'config.yaml').read_text())
        self.assertEqual(config['interface-name'], 'eth0')
        self.assertEqual(config['rules'][:2], ['DOMAIN-SUFFIX,example.org,DIRECT', 'DOMAIN-SUFFIX,example.net,DIRECT'])
        self.assertNotIn('interfaceNameMode', config)
        self.assertEqual(config['tun']['route-address'], ['10.20.0.0/16'])
        self.assertEqual(config['tun']['include-uid'], [0, 1234])
        self.assertEqual(config['tun']['exclude-src-port'], [3478, 5349])
        self.assertEqual(config['tun']['exclude-dst-port'], [19302])
        self.assertEqual(config['tun']['route-exclude-address'], [])
        self.assertEqual(self.request('POST', '/api/subscription/refresh', {}, admin=True)[0], 204)
        refreshed = yaml.safe_load((Path(self.directory.name) / 'config.yaml').read_text())
        self.assertEqual(refreshed['tun']['route-address'], ['10.20.0.0/16'])
        self.assertEqual(refreshed['tun']['exclude-src-port'], [3478, 5349])
        self.assertEqual(refreshed['rules'][:2], config['rules'][:2])
        config_before = (Path(self.directory.name) / 'config.yaml').read_bytes()
        network_before = (Path(self.directory.name) / 'network.json').read_bytes()
        REJECT_RELOAD = True
        try:
            failed = {**settings, 'tunOverride': {**settings['tunOverride'], 'mtu': 1500}}
            self.assertEqual(self.request('POST', '/api/network', failed, admin=True)[0], 400)
        finally:
            REJECT_RELOAD = False
        self.assertEqual((Path(self.directory.name) / 'config.yaml').read_bytes(), config_before)
        self.assertEqual((Path(self.directory.name) / 'network.json').read_bytes(), network_before)
        for overrides in ({'mtu': 1279}, {'include-uid': ['1000']},
                          {'exclude-src-port': [0]}, {'route-address': ['not-cidr']}):
            invalid = {**settings, 'tunOverride': overrides}
            self.assertEqual(self.request('POST', '/api/network', invalid, admin=True)[0], 400)
        self.assertEqual(self.request('POST', '/api/network', {'bypassDomain': ['bad,REJECT']}, admin=True)[0], 400)
        self.assertEqual(self.request('GET', '/api/location?ip=127.0.0.1')[0], 400)
        self.assertEqual(self.request('POST', '/api/network', {'bypassDomain': []}, admin=True)[0], 204)
        cleared = yaml.safe_load((Path(self.directory.name) / 'config.yaml').read_text())
        self.assertFalse(any('example.org' in rule for rule in cleared['rules']))

    def test_patch_is_limited_to_configs(self):
        count = len(REQUESTS)
        status, _ = self.request("PATCH", "/mihomo/proxies", {"mode": "global"})
        self.assertEqual(status, 405)
        self.assertEqual(len(REQUESTS), count)


if __name__ == "__main__":
    unittest.main(verbosity=2)
