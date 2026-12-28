#!/usr/bin/env python3
"""统一网关 Socket 服务：面板、订阅导入、mihomo API 转发。"""

import base64
import grp
import hashlib
import ipaddress
import json
import os
import socket
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import threading
import urllib.error
import urllib.parse
import urllib.request

APP_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(APP_DIR, "lib"))

import yaml
from config_utils import controller_secret, network_settings, prepare_config, saved_mode, tun_enabled
from http.server import SimpleHTTPRequestHandler
from socketserver import ThreadingMixIn, UnixStreamServer

PREFIX = os.environ.get("GATEWAY_PREFIX", "/app/skyward")
WWW_DIR = os.environ["WWW_DIR"]
SOCKET_PATH = os.environ["SOCKET_PATH"]
PKGVAR = os.environ.get("TRIM_PKGVAR", "")
UPSTREAM = "http://127.0.0.1:19092"
SOURCE_CONFIG = "/home/liyang/.config/mihomo/config.yaml"
CONFIG_PATH = os.path.join(PKGVAR, "config.yaml")
SUBSCRIPTION_PATH = os.path.join(PKGVAR, "subscription.url")
SUB_INFO = Path(PKGVAR) / 'subscription-info.json'
PROFILE_LOCK = threading.RLock()
CONTROL = os.environ.get('SKYWARD_CONTROL')
SOCKET_GROUP = os.environ.get("SOCKET_GROUP", "www-data")
ALLOWED_SEGMENTS = {"proxies", "connections", "rules", "configs", "version"}
YAML_HEADERS = ("port:", "mixed-port:", "proxies:", "proxy-groups:", "rules:", "dns:", "allow-lan:")

JSON = "application/json; charset=utf-8"


def process_alive(name):
    try:
        with open(os.path.join(PKGVAR, name), encoding="utf-8") as handle:
            pid = int(handle.read().strip())
        os.kill(pid, 0)
        return True
    except (OSError, ValueError):
        return False


def current_subscription():
    try:
        with open(SUBSCRIPTION_PATH, encoding="utf-8") as handle:
            return handle.read().strip()
    except OSError:
        return ""


CORE_KIND = {"stamp": None, "kind": "go"}


def core_kind():
    """Which kernel is running: the Rust rewrite answers /version with a core
    name; mihomo does not. Cached per core.pid so the panel refresh costs one
    extra request only after a start."""
    try:
        stamp = (Path(PKGVAR) / "core.pid").stat().st_mtime_ns
    except OSError:
        return CORE_KIND["kind"] if CORE_KIND["stamp"] else "go"
    if CORE_KIND["stamp"] == stamp:
        return CORE_KIND["kind"]
    kind = "go"
    try:
        status, body, _ = upstream("GET", "version")
        if status == 200 and json.loads(body).get("core") == "skyward-core-rust":
            kind = "rust"
    except (OSError, ValueError):
        pass
    CORE_KIND.update(stamp=stamp, kind=kind)
    return kind


def rust_proxies(payload):
    """Rust lists proxies as an array of {name,type,members,selected}; the
    panel reads mihomo's map with all/now/history."""
    items = json.loads(payload)
    if not isinstance(items, list):
        return payload
    proxies = {}
    for item in items:
        if not isinstance(item, dict) or item.get("hidden") or not item.get("name"):
            continue
        entry = {"name": item["name"], "type": item.get("type", ""), "history": []}
        members = item.get("members") or []
        if members:
            entry["all"] = members
        if item.get("selected"):
            entry["now"] = item["selected"]
        proxies[item["name"]] = entry
    return json.dumps({"proxies": proxies}).encode()


def rust_rules(payload):
    """Rust lists rules as an array; mihomo wraps them in {"rules": [...]}
    and the panel reads that field, so an unwrapped list showed zero rules."""
    items = json.loads(payload)
    if isinstance(items, list):
        return json.dumps({"rules": items}).encode()
    return payload


def upstream(method, sub_path, body=b"", content_type=""):
    if CONTROL and not process_alive('core.pid'):
        return 503, json.dumps({'error': '请先开启代理'}).encode(), JSON
    url = UPSTREAM + "/" + sub_path.lstrip("/")
    headers = {"Authorization": "Bearer " + controller_secret()}
    if content_type:
        headers["Content-Type"] = content_type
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


def script_path(raw):
    key = hashlib.sha256(raw.strip().encode()).hexdigest()
    return Path(PKGVAR) / f"policy-{key}.json"


def read_script(raw):
    try:
        return json.loads(script_path(raw).read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {"enabled": False, "source": ""}


def apply_script(config, script):
    if not isinstance(script, dict) or type(script.get('enabled')) is not bool:
        raise ValueError('脚本设置无效')
    source = script.get('source')
    if 'name' in script and (not isinstance(script['name'], str) or not 1 <= len(script['name']) <= 80):
        raise ValueError('脚本名称无效')
    if 'scripts' in script:
        scripts = script['scripts']
        if not isinstance(scripts, list) or len(scripts) > 32 or not all(
            isinstance(item, dict) and isinstance(item.get('name'), str) and 1 <= len(item['name']) <= 80 and
            isinstance(item.get('source'), str) and len(item['source'].encode()) <= 256 * 1024 for item in scripts):
            raise ValueError('脚本列表无效')
    if not isinstance(source, str) or len(source.encode()) > 256 * 1024:
        raise ValueError('脚本须为 256 KiB 以内的文本')
    if not script['enabled']:
        return config
    if not source.strip():
        raise ValueError('请填写 JavaScript 脚本')
    try:
        worker = subprocess.run(
            [sys.executable, os.path.join(APP_DIR, 'policy_worker.py')],
            input=json.dumps({'source': source, 'config': config}, allow_nan=False).encode(),
            stdout=subprocess.PIPE, timeout=3, check=True,
        )
    except subprocess.TimeoutExpired:
        raise ValueError('分流脚本执行超时') from None
    except subprocess.CalledProcessError:
        raise ValueError('脚本引擎未能完成执行') from None
    result = json.loads(worker.stdout)
    if 'error' in result:
        raise ValueError('分流脚本错误：' + result['error'])
    output = result['config']
    if not isinstance(output, dict) or not output:
        raise ValueError('main(config) 必须返回配置对象')
    for key, item_type in [('rules', str), ('proxy-groups', dict), ('proxies', dict)]:
        items = output.get(key, [])
        if not isinstance(items, list) or not all(isinstance(i, item_type) for i in items):
            raise ValueError(f'脚本返回的 {key} 格式无效')
    output['mode'] = 'rule'
    return output


def replace_text(path, text):
    with tempfile.NamedTemporaryFile(dir=PKGVAR, delete=False, mode='w', encoding='utf-8') as f:
        try:
            f.write(text)
            f.close()
            os.replace(f.name, path)
        finally:
            Path(f.name).unlink(missing_ok=True)


def save_and_reload(config, subscription="", script=None, *, tun=None, info=None, network=None):
    settings = network_settings(PKGVAR) if network is None else network
    config = prepare_config(config, controller_secret(), tun_enabled(PKGVAR) if tun is None else tun, settings)
    config['mode'] = saved_mode(PKGVAR) or config['mode']
    text = yaml.safe_dump(
        config, allow_unicode=True, sort_keys=False, default_flow_style=False
    )
    changes = {Path(CONFIG_PATH): text, Path(SUBSCRIPTION_PATH): subscription}
    if info is not None:
        changes[SUB_INFO] = json.dumps(info)
    if tun is not None:
        changes[Path(PKGVAR) / 'tun.enabled'] = '1' if tun else '0'
    if network is not None:
        changes[Path(PKGVAR) / 'network.json'] = json.dumps(network, ensure_ascii=False)
    if script is not None:
        changes[script_path(subscription)] = json.dumps(script)
    with PROFILE_LOCK:
        previous = {}
        accepted = False
        try:
            for path, value in changes.items():
                previous[path] = path.read_text(encoding='utf-8') if path.exists() else None
                replace_text(path, value)
            if CONTROL and not process_alive('core.pid'):
                accepted = True
                return 204, b'', JSON
            response = upstream('PUT', 'configs?force=true',
                                json.dumps({'path': CONFIG_PATH}).encode(), 'application/json')
            accepted = 200 <= response[0] < 300
            return response
        finally:
            if not accepted:
                for path, value in previous.items():
                    if value is None:
                        path.unlink(missing_ok=True)
                    else:
                        replace_text(path, value)


def update_subscription(path, payload):
    with PROFILE_LOCK:
        if path.endswith('/import'):
            return import_local_config()
        if not isinstance(payload, dict):
            raise ValueError('请求格式无效')
        raw = payload.get('url') if path.endswith('/subscription') else current_subscription()
        if not isinstance(raw, str) or not raw.strip():
            raise ValueError('尚未设置订阅链接')
        raw = raw.strip()
        script = read_script(raw)
        if path.endswith('/script'):
            if payload.get('url') != raw:
                raise ValueError('订阅已切换，请刷新面板')
            script = payload.get('script')
        downloaded, info = load_subscription(raw)
        config = apply_script(downloaded, script)
        return save_and_reload(config, raw, script if path.endswith('/script') else None, info=info)


def load_subscription(raw):
    raw = raw.strip()
    if raw.startswith(("clash://", "clashmeta://", "flclash://")):
        params = urllib.parse.parse_qs(urllib.parse.urlparse(raw).query)
        raw = params.get("url", [raw])[0]

    if not raw.startswith(("http://", "https://")):
        raise ValueError("请输入 http(s) 订阅链接，或 clash://install-config 链接")

    with urllib.request.urlopen(raw, timeout=30) as response:
        data = response.read()
        info = {'updated': int(time.time()), 'host': urllib.parse.urlsplit(raw).hostname}
        for pair in response.headers.get('Subscription-Userinfo', '').split(';'):
            name, _, value = pair.strip().partition('=')
            value = value.strip()
            if name.strip() in ('upload', 'download', 'total', 'expire') and value.isdecimal() and len(value) <= 18:
                info[name.strip()] = int(value)

    text = data.decode("utf-8", errors="replace")
    if not text.lstrip().startswith(YAML_HEADERS):
        try:
            decoded = base64.b64decode(text.strip()).decode("utf-8", errors="replace")
            if decoded.lstrip().startswith(YAML_HEADERS):
                text = decoded
        except (ValueError, UnicodeError):
            pass

    config = yaml.safe_load(text)
    if not isinstance(config, dict):
        raise ValueError("订阅内容不是有效的 Clash YAML")
    info['nodes'] = len(config.get('proxies') or [])
    return config, info


def import_local_config():
    with open(SOURCE_CONFIG, encoding="utf-8") as handle:
        config = yaml.safe_load(handle.read())
    if not isinstance(config, dict):
        raise ValueError("本机 mihomo 配置不是有效的 Clash YAML")
    return save_and_reload(config)


def read_logs(limit=300):
    lines = []
    for name in ("core.log", "web.log"):
        try:
            with open(os.path.join(PKGVAR, name), encoding="utf-8", errors="replace") as handle:
                lines.extend(handle.readlines())
        except OSError:
            pass
    return "".join(lines[-limit:])


def read_config_text():
    with open(CONFIG_PATH, encoding="utf-8") as handle:
        config = yaml.safe_load(handle)
    config.pop("secret", None)
    return yaml.safe_dump(
        config, allow_unicode=True, sort_keys=False, default_flow_style=False
    )


def save_config_text(text):
    config = yaml.safe_load(text)
    if not isinstance(config, dict):
        raise ValueError("配置不是有效的 Clash YAML")
    return save_and_reload(config, current_subscription())


def validate_network_settings(payload):
    if not isinstance(payload, dict):
        raise ValueError('网络设置格式无效')
    allowed_settings = set(network_settings(PKGVAR)) | {'tunEnabled'}
    if not set(payload).issubset(allowed_settings):
        raise ValueError('包含不支持的网络设置')
    settings = {**network_settings(PKGVAR), **payload}
    if 'tunEnabled' in settings and type(settings['tunEnabled']) is not bool:
        raise ValueError('TUN 开关值无效')
    for key in ('bypassPrivateRoute', 'disableKeepAlive'):
        if type(settings.get(key)) is not bool:
            raise ValueError(f'{key} 设置无效')
    for key, minimum, maximum in (('keepAliveIdle', 0, 3600), ('keepAliveInterval', 0, 3600), ('routingMark', 0, 0xFFFFFFFF)):
        value = settings.get(key)
        if type(value) is not int or not minimum <= value <= maximum:
            raise ValueError(f'{key} 必须在 {minimum} 到 {maximum} 之间')
    if settings.get('stack') not in ('gvisor', 'system', 'mixed'):
        raise ValueError('协议栈无效')
    if settings.get('interfaceNameMode') not in ('clear', 'follow', 'custom'):
        raise ValueError('出站网卡模式无效')
    if not isinstance(settings.get('interfaceName'), str) or len(settings['interfaceName']) > 128:
        raise ValueError('网卡名称无效')
    if settings['interfaceNameMode'] == 'custom' and not settings['interfaceName'].strip():
        raise ValueError('自定义网卡名称不能为空')
    if settings.get('webrtcGuard') not in ('block', 'proxy', 'off'):
        raise ValueError('WebRTC 防护模式无效')
    domains = settings.get('bypassDomain')
    if not isinstance(domains, list) or len(domains) > 256 or not all(isinstance(item, str) and 0 < len(item) <= 253 for item in domains):
        raise ValueError('绕过域名列表无效')
    for domain in domains:
        name = domain.removeprefix('*.').rstrip('.')
        try:
            labels = name.encode('idna').decode().split('.')
        except UnicodeError:
            raise ValueError('排除域名格式无效') from None
        if any(not label or len(label) > 63 or label.startswith('-') or label.endswith('-') or
               not all(c.isascii() and (c.isalnum() or c in '-*') for c in label) for label in labels):
            raise ValueError('排除域名格式无效')
    settings['bypassDomain'] = list(dict.fromkeys(domain.removeprefix('*.').rstrip('.').encode('idna').decode().lower() for domain in domains))
    overrides = settings.get('tunOverride')
    allowed = {'mtu', 'congestion-controller', 'route-address', 'route-exclude-address', 'dns-hijack', 'udp-timeout', 'disable-icmp-forwarding', 'gso', 'strict-route', 'include-interface', 'exclude-interface', 'include-uid', 'exclude-uid', 'exclude-src-port', 'exclude-dst-port'}
    if not isinstance(overrides, dict) or not set(overrides).issubset(allowed):
        raise ValueError('TUN 覆写设置无效')
    list_limits = {'route-address': 253, 'route-exclude-address': 253, 'dns-hijack': 253,
                   'include-interface': 128, 'exclude-interface': 128}
    for key, item_limit in list_limits.items():
        if key in overrides and (not isinstance(overrides[key], list) or len(overrides[key]) > 256 or not all(isinstance(item, str) and 0 < len(item) <= item_limit for item in overrides[key])):
            raise ValueError(f'{key} 列表无效')
    for key in ('route-address', 'route-exclude-address'):
        try:
            if key in overrides:
                for item in overrides[key]:
                    ipaddress.ip_network(item, strict=False)
        except ValueError:
            raise ValueError(f'{key} 必须是有效的 CIDR 地址') from None
    for key in ('include-uid', 'exclude-uid', 'exclude-src-port', 'exclude-dst-port'):
        limit = 0xFFFFFFFF if 'uid' in key else 65535
        if key in overrides and (not isinstance(overrides[key], list) or len(overrides[key]) > 256 or not all(type(item) is int and 0 <= item <= limit for item in overrides[key])):
            raise ValueError(f'{key} 列表无效')
    if 'mtu' in overrides and (type(overrides['mtu']) is not int or not 1280 <= overrides['mtu'] <= 65535):
        raise ValueError('mtu 必须在 1280 到 65535 之间')
    if 'udp-timeout' in overrides and (type(overrides['udp-timeout']) is not int or not 1 <= overrides['udp-timeout'] <= 0xFFFFFFFF):
        raise ValueError('udp-timeout 数值无效')
    for key in ('exclude-src-port', 'exclude-dst-port'):
        if key in overrides and any(item == 0 for item in overrides[key]):
            raise ValueError(f'{key} 端口必须在 1 到 65535 之间')
    if 'congestion-controller' in overrides and overrides['congestion-controller'] not in ('reno', 'cubic', 'bbr'):
        raise ValueError('congestion-controller 值无效')
    for key in ('strict-route', 'disable-icmp-forwarding', 'gso'):
        if key in overrides and type(overrides[key]) is not bool:
            raise ValueError(f'{key} 开关无效')
    return settings


def check_ip(use_proxy, address=''):
    if use_proxy:
        proxy = urllib.request.ProxyHandler({
            "http": "http://127.0.0.1:7892",
            "https": "http://127.0.0.1:7892",
        })
    else:
        proxy = urllib.request.ProxyHandler({})
    opener = urllib.request.build_opener(proxy)
    try:
        with opener.open('https://ipwho.is/' + address + '?lang=zh-CN', timeout=5) as response:
            info = json.load(response)
        if info.get('success') and info.get('ip'):
            return {'ip': str(ipaddress.ip_address(info['ip'])),
                    'region': info.get('region'), 'country': info.get('country'),
                    'org': (info.get('connection') or {}).get('org'),
                    'lat': info.get('latitude'), 'lon': info.get('longitude')}
    except (OSError, ValueError, AttributeError):
        pass
    if address:
        raise ValueError('暂时无法定位目标 IP')
    with opener.open('https://api.ipify.org?format=json', timeout=6) as response:
        return {'ip': str(ipaddress.ip_address(json.load(response).get('ip')))}


def local_ip():
    for version in ('-4', '-6'):
        try:
            routes = json.loads(subprocess.run(
                ['ip', '-j', version, 'route', 'show', 'table', 'main', 'default'],
                capture_output=True, text=True, timeout=2, check=True,
            ).stdout)
            for route in sorted(routes, key=lambda item: item.get('metric', 0)):
                device = route.get('dev', '')
                if not device or device.lower() in ('lo', 'skyward') or (Path('/sys/class/net') / device / 'tun_flags').exists():
                    continue
                address = route.get('prefsrc')
                if not address:
                    interfaces = json.loads(subprocess.run(
                        ['ip', '-j', version, 'address', 'show', 'dev', device],
                        capture_output=True, text=True, timeout=2, check=True,
                    ).stdout)
                    address = next((item['local'] for interface in interfaces
                                    for item in interface.get('addr_info', [])
                                    if item.get('scope') == 'global'), None)
                if address:
                    parsed = ipaddress.ip_address(address)
                    if not (parsed.is_loopback or parsed.is_link_local or parsed.is_unspecified or parsed.is_multicast):
                        return str(parsed)
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
    return None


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

    def send_head(self):
        self.dashboard = self.translate_path(self.path) == os.path.join(WWW_DIR, "index.html")
        if self.dashboard:
            del self.headers["If-Modified-Since"]
        return super().send_head()

    def end_headers(self):
        if getattr(self, "dashboard", False):
            self.send_header("Cache-Control", "no-store")
        super().end_headers()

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

    def is_admin(self):
        return self.headers.get("X-Trim-Isadmin") == "true"

    def proxy(self, method):
        split = urllib.parse.urlsplit(self.path)
        sub_path = split.path[len(PREFIX) + len("/mihomo/"):]
        if sub_path.split("/")[0] not in ALLOWED_SEGMENTS:
            return self.send_json(403, json.dumps({"error": "forbidden"}).encode())
        if split.query:
            sub_path += "?" + split.query
        body = self.body_bytes() if method != "GET" else b""
        status, payload, content_type = upstream(
            method, sub_path, body, self.headers.get("Content-Type", "")
        )
        path_only = sub_path.split("?", 1)[0]
        if status == 200 and method == "GET" and path_only == "proxies" and core_kind() == "rust":
            payload = rust_proxies(payload)
        if status == 200 and method == "GET" and path_only == "rules" and core_kind() == "rust":
            payload = rust_rules(payload)
        if method == "GET" and path_only == "configs" and status == 200:
            config = json.loads(payload)
            config.pop("secret", None)
            payload = json.dumps(config).encode("utf-8")
        return self.send_json(status, payload, content_type)

    def do_GET(self):
        split = urllib.parse.urlsplit(self.path)
        path = split.path
        if path == PREFIX + "/api/status":
            raw = current_subscription()
            state = {"core": process_alive("core.pid"), "subscription": raw, "tun": tun_enabled(PKGVAR),
                     "localIp": local_ip(), "coreKind": core_kind()}
            if state['core']:
                try:
                    state['started'] = int((Path(PKGVAR) / 'core.pid').stat().st_mtime)
                except FileNotFoundError:
                    state['core'] = False
            if raw:
                try:
                    state['info'] = json.loads(SUB_INFO.read_text(encoding='utf-8'))
                except (OSError, ValueError):
                    pass
            if raw and self.is_admin():
                state['script'] = read_script(raw)
                self.dashboard = True
            return self.send_json(200, json.dumps(state).encode())
        if path == PREFIX + '/api/network':
            settings = network_settings(PKGVAR)
            settings['tunEnabled'] = tun_enabled(PKGVAR)
            return self.send_json(200, json.dumps(settings, ensure_ascii=False).encode())
        if path == PREFIX + "/api/logs":
            return self.send_json(200, read_logs().encode("utf-8"), "text/plain; charset=utf-8")
        if path == PREFIX + "/api/config":
            try:
                return self.send_json(200, read_config_text().encode("utf-8"), "text/plain; charset=utf-8")
            except OSError as error:
                return self.send_json(500, json.dumps({"error": str(error)}).encode())
        if path == PREFIX + "/api/check":
            mode = urllib.parse.parse_qs(split.query).get("mode", ["proxy"])[0]
            try:
                return self.send_json(200, json.dumps(check_ip(mode != 'direct')).encode())
            except (OSError, ValueError) as error:
                return self.send_json(502, json.dumps({"error": str(error)}).encode())
        if path == PREFIX + '/api/location':
            try:
                address = ipaddress.ip_address(urllib.parse.parse_qs(split.query).get('ip', [''])[0])
                if not address.is_global:
                    raise ValueError('仅支持公网 IP 定位')
            except ValueError as error:
                return self.send_json(400, json.dumps({'error': str(error)}).encode())
            try:
                return self.send_json(200, json.dumps(check_ip(False, str(address))).encode())
            except (OSError, ValueError) as error:
                return self.send_json(502, json.dumps({'error': str(error)}).encode())
        if path.startswith(PREFIX + "/mihomo/"):
            return self.proxy("GET")
        super().do_GET()

    def do_POST(self):
        path = urllib.parse.urlsplit(self.path).path
        if path == PREFIX + '/api/network':
            if not self.is_admin():
                return self.send_json(403, b'{}')
            try:
                settings = validate_network_settings(json.loads(self.body_bytes()))
                enable_tun = settings.pop('tunEnabled', None)
                with PROFILE_LOCK:
                    config = yaml.safe_load(Path(CONFIG_PATH).read_text(encoding='utf-8'))
                    result = save_and_reload(config, current_subscription(), tun=enable_tun, network=settings)
                return self.send_json(*result)
            except (ValueError, OSError, yaml.YAMLError) as error:
                return self.send_json(400, json.dumps({'error': str(error)}).encode())
        if path == PREFIX + '/api/tun':
            if not self.is_admin():
                return self.send_json(403, b'{}')
            try:
                payload = json.loads(self.body_bytes())
                if not isinstance(payload, dict) or not isinstance(payload.get('enable'), bool):
                    raise ValueError('TUN 开关值无效')
                with PROFILE_LOCK:
                    config = yaml.safe_load(Path(CONFIG_PATH).read_text(encoding='utf-8'))
                    result = save_and_reload(config, current_subscription(), tun=payload['enable'])
                return self.send_json(*result)
            except (ValueError, OSError, yaml.YAMLError) as error:
                return self.send_json(400, json.dumps({'error': str(error)}).encode())
        if path in (PREFIX + '/api/core/start', PREFIX + '/api/core/stop'):
            if not self.is_admin():
                return self.send_json(403, b'{}')
            try:
                with PROFILE_LOCK, socket.socket(socket.AF_UNIX) as control:
                    control.settimeout(24)
                    control.connect(CONTROL or os.path.join(PKGVAR, 'control.sock'))
                    control.sendall(path.rsplit('/', 1)[1].encode())
                    if control.recv(16) != b'ok':
                        raise OSError()
            except OSError:
                return self.send_json(503, json.dumps({'error': '代理启停失败，请查看内核日志'}).encode())
            return self.send_json(204, b'')
        if path == PREFIX + "/api/config":
            if not self.is_admin():
                return self.send_json(403, json.dumps({"error": "admin only"}).encode())
            try:
                text = self.body_bytes().decode("utf-8")
                with PROFILE_LOCK:
                    status, body, content_type = save_config_text(text)
            except (OSError, ValueError, yaml.YAMLError, UnicodeError) as error:
                return self.send_json(400, json.dumps({"error": str(error)}).encode())
            return self.send_json(status, body, content_type)
        if path in (
            PREFIX + "/api/subscription",
            PREFIX + "/api/subscription/refresh",
            PREFIX + "/api/subscription/script",
            PREFIX + "/api/import",
        ):
            if not self.is_admin():
                return self.send_json(403, json.dumps({"error": "admin only"}).encode())
            try:
                payload = json.loads(self.body_bytes() or b'{}')
                status, body, content_type = update_subscription(path, payload)
            except (OSError, ValueError, TypeError, RecursionError, yaml.YAMLError, urllib.error.URLError) as error:
                message = json.dumps({"error": str(error)}).encode()
                return self.send_json(400, message)
            return self.send_json(status, body, content_type)
        if path.startswith(PREFIX + "/mihomo/"):
            if path == PREFIX + "/mihomo/configs" and not self.is_admin():
                return self.send_json(403, json.dumps({"error": "admin only"}).encode())
            return self.proxy("POST")
        self.send_json(405, json.dumps({"error": "method not allowed"}).encode())

    def do_PUT(self):
        path = urllib.parse.urlsplit(self.path).path
        if path == PREFIX + "/mihomo/configs" and not self.is_admin():
            return self.send_json(403, json.dumps({"error": "admin only"}).encode())
        if path.startswith(PREFIX + "/mihomo/"):
            return self.proxy("PUT")
        self.send_json(405, json.dumps({"error": "method not allowed"}).encode())

    def do_PATCH(self):
        path = urllib.parse.urlsplit(self.path).path
        if path == PREFIX + "/mihomo/configs" and not self.is_admin():
            return self.send_json(403, json.dumps({"error": "admin only"}).encode())
        if path == PREFIX + "/mihomo/configs":
            body = self.body_bytes()
            try:
                payload = json.loads(body)
            except ValueError:
                return self.send_json(400, b'{}')
            if not isinstance(payload, dict):
                return self.send_json(400, b'{}')
            with PROFILE_LOCK:
                result = upstream('PATCH', 'configs', body, self.headers.get('Content-Type', ''))
                if 200 <= result[0] < 300 and payload.get('mode') in ('rule', 'global', 'direct'):
                    try:
                        replace_text(Path(PKGVAR) / 'proxy.mode', payload['mode'])
                    except OSError:
                        return self.send_json(500, json.dumps({'error': '模式已切换，但无法保存偏好'}).encode())
            return self.send_json(*result)
        self.send_json(405, json.dumps({"error": "method not allowed"}).encode())

    def do_DELETE(self):
        path = urllib.parse.urlsplit(self.path).path
        if path == PREFIX + "/mihomo/configs" and not self.is_admin():
            return self.send_json(403, json.dumps({"error": "admin only"}).encode())
        if path.startswith(PREFIX + "/mihomo/"):
            return self.proxy("DELETE")
        self.send_json(405, json.dumps({"error": "method not allowed"}).encode())


class Server(ThreadingMixIn, UnixStreamServer):
    daemon_threads = True


if os.path.exists(SOCKET_PATH):
    os.unlink(SOCKET_PATH)

with Server(SOCKET_PATH, Handler) as httpd:
    os.chown(SOCKET_PATH, os.getuid(), grp.getgrnam(SOCKET_GROUP).gr_gid)
    os.chmod(SOCKET_PATH, 0o660)
    httpd.serve_forever()
