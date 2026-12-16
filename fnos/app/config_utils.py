#!/usr/bin/env python3

import json
import os
from pathlib import Path
import secrets
import sys

APP_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(APP_DIR, "lib"))

import yaml


ROUTE_EXCLUSIONS = (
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
)
DEFAULT_NETWORK = {
    "bypassDomain": [],
    "bypassPrivateRoute": True,
    "stack": "gvisor",
    "interfaceNameMode": "clear",
    "interfaceName": "",
    "tunOverride": {},
    "webrtcGuard": "block",
    "disableKeepAlive": False,
    "keepAliveIdle": 15,
    "keepAliveInterval": 30,
    "routingMark": 0,
}
TUN_ROUTE_OVERRIDES = (
    "route-address",
    "route-address-set",
    "route-exclude-address-set",
    "inet4-route-address",
    "inet6-route-address",
    "inet4-route-exclude-address",
    "inet6-route-exclude-address",
    "include-interface",
    "exclude-interface",
    "include-uid",
    "exclude-uid",
    "exclude-src-port",
    "exclude-dst-port",
    "include-uid-range",
    "exclude-uid-range",
    "include-mac-address",
    "exclude-mac-address",
    "mtu",
    "congestion-controller",
    "dns-hijack",
    "udp-timeout",
    "disable-icmp-forwarding",
    "gso",
    "strict-route",
)
DISABLED_TOP_LEVEL = (
    "external-controller-tls",
    "external-controller-unix",
    "external-controller-pipe",
    "iptables",
    "listeners",
    "ss-config",
    "tunnels",
    "tuic-server",
    "vmess-config",
)


def controller_secret(path=None):
    secret_path = path or os.environ["CORE_SECRET_FILE"]
    with open(secret_path, encoding="utf-8") as handle:
        secret = handle.read().strip()
    if not secret:
        raise ValueError("mihomo controller secret is empty")
    return secret


def ensure_controller_secret(path):
    secret_path = Path(path)
    secret_path.parent.mkdir(parents=True, exist_ok=True)
    try:
        descriptor = os.open(
            secret_path,
            os.O_WRONLY | os.O_CREAT | os.O_EXCL,
            0o600,
        )
    except FileExistsError:
        controller_secret(secret_path)
        os.chmod(secret_path, 0o600)
        return
    with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
        handle.write(secrets.token_hex(32))


def tun_enabled(directory):
    try:
        return (Path(directory) / 'tun.enabled').read_text().strip() == '1'
    except FileNotFoundError:
        return True


def saved_mode(directory):
    try:
        mode = (Path(directory) / 'proxy.mode').read_text().strip()
        return mode if mode in ('rule', 'global', 'direct') else None
    except FileNotFoundError:
        return None


def network_settings(directory):
    try:
        data = json.loads((Path(directory) / 'network.json').read_text(encoding='utf-8'))
    except (OSError, ValueError):
        data = {}
    return {**DEFAULT_NETWORK, **(data if isinstance(data, dict) else {})}


def prepare_config(config, secret, enable_tun=True, settings=None):
    settings = {**DEFAULT_NETWORK, **(settings or {})}
    config["mixed-port"] = 7892
    config["port"] = 0
    config["socks-port"] = 0
    config["redir-port"] = 0
    config["tproxy-port"] = 0
    config["allow-lan"] = False
    config["bind-address"] = "127.0.0.1"
    config["external-controller"] = "127.0.0.1:19092"
    config["secret"] = secret
    config["ipv6"] = True
    config["disable-keep-alive"] = bool(settings['disableKeepAlive'])
    config["keep-alive-idle"] = _bounded_int(settings['keepAliveIdle'], 0, 3600, 15)
    config["keep-alive-interval"] = _bounded_int(settings['keepAliveInterval'], 0, 3600, 30)
    config["routing-mark"] = _bounded_int(settings['routingMark'], 0, 0xFFFFFFFF, 0)
    if settings['interfaceNameMode'] == 'custom':
        config['interface-name'] = settings['interfaceName']
    elif settings['interfaceNameMode'] == 'clear':
        config['interface-name'] = ''
    for key in DISABLED_TOP_LEVEL:
        config.pop(key, None)

    mode = config.get("mode")
    if mode not in ("direct", "rule", "global"):
        config["mode"] = "rule"

    tun = config.get("tun")
    if not isinstance(tun, dict):
        tun = {}
        config["tun"] = tun
    tun["enable"] = enable_tun
    tun["stack"] = settings['stack'] if settings['stack'] in ('gvisor', 'system', 'mixed') else 'gvisor'
    tun["auto-route"] = True
    tun["auto-detect-interface"] = True
    tun["auto-redirect"] = False
    tun["dns-mode"] = "disabled"
    tun["dns-hijack"] = []
    tun["strict-route"] = False
    for key in TUN_ROUTE_OVERRIDES:
        tun.pop(key, None)
    tun["include-interface"] = ["lo"]
    tun.pop("iproute2-table-index", None)
    tun.pop("iproute2-rule-index", None)
    overrides = settings.get('tunOverride', {})
    allowed = {'mtu', 'congestion-controller', 'route-address', 'route-exclude-address', 'dns-hijack', 'udp-timeout', 'disable-icmp-forwarding', 'gso', 'strict-route', 'include-interface', 'exclude-interface', 'include-uid', 'exclude-uid', 'exclude-src-port', 'exclude-dst-port'}
    if isinstance(overrides, dict):
        for key in allowed & overrides.keys():
            tun[key] = overrides[key]
    if settings['bypassPrivateRoute']:
        excluded = tun.get('route-exclude-address')
        if not isinstance(excluded, list):
            excluded = []
        tun['route-exclude-address'] = list(dict.fromkeys([*ROUTE_EXCLUSIONS, *excluded]))
    elif 'route-exclude-address' not in overrides:
        tun['route-exclude-address'] = []
    _apply_webrtc(config, settings['webrtcGuard'])
    rules = config.get('rules', [])
    previous = config.pop('x-skyward-bypass-rules', [])
    if isinstance(rules, list):
        bypass = [('DOMAIN-WILDCARD,' if '*' in domain.removeprefix('*.') else 'DOMAIN-SUFFIX,') + domain.removeprefix('*.').lower() + ',DIRECT'
                  for domain in settings['bypassDomain']]
        config['rules'] = bypass + [rule for rule in rules if rule not in previous]
        config['x-skyward-bypass-rules'] = bypass

    dns = config.get("dns")
    if not isinstance(dns, dict):
        dns = {}
        config["dns"] = dns
    dns["enable"] = True
    dns["enhanced-mode"] = "normal"
    dns["listen"] = "127.0.0.1:1055"
    if not dns.get("nameserver"):
        dns["nameserver"] = ["223.5.5.5", "1.1.1.1"]

    ntp = config.get("ntp")
    if isinstance(ntp, dict):
        ntp["write-to-system"] = False

    return config


def _bounded_int(value, minimum, maximum, default):
    return value if type(value) is int and minimum <= value <= maximum else default


def _apply_webrtc(config, guard):
    rules = config.get('rules')
    if not isinstance(rules, list):
        return
    managed = ('DST-PORT,3478,', 'DST-PORT,5349,', 'DST-PORT,19302,', 'DOMAIN-KEYWORD,stun,')
    rules = [rule for rule in rules if not (isinstance(rule, str) and rule.startswith(managed))]
    if guard not in ('block', 'proxy', 'off'):
        guard = 'block'
    if guard != 'off':
        target = 'REJECT'
        if guard == 'proxy':
            match = next((rule for rule in reversed(rules) if isinstance(rule, str) and rule.startswith('MATCH,')), None)
            if match:
                target = match.rsplit(',', 1)[-1]
        rules[:0] = [f'DST-PORT,{port},{target}' for port in (3478, 5349, 19302)] + [f'DOMAIN-KEYWORD,stun,{target}']
    config['rules'] = rules


def prepare_config_file(path):
    config_path = Path(path)
    with config_path.open(encoding="utf-8") as handle:
        config = yaml.safe_load(handle) or {}
    if not isinstance(config, dict):
        raise ValueError("配置不是有效的 Clash YAML")

    prepared = prepare_config(config, controller_secret(), tun_enabled(config_path.parent), network_settings(config_path.parent))
    prepared['mode'] = saved_mode(config_path.parent) or prepared['mode']
    temporary_path = config_path.with_suffix(config_path.suffix + ".tmp")
    with temporary_path.open("w", encoding="utf-8") as handle:
        yaml.safe_dump(
            prepared,
            handle,
            allow_unicode=True,
            sort_keys=False,
            default_flow_style=False,
        )
    os.chmod(temporary_path, config_path.stat().st_mode & 0o777)
    os.replace(temporary_path, config_path)


if __name__ == "__main__":
    if sys.argv[1] == "init-secret":
        ensure_controller_secret(sys.argv[2])
    else:
        prepare_config_file(sys.argv[1])
