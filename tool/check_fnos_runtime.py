import http.client
import json
import os
from pathlib import Path
import pwd
import shutil
import socket
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "fnos/app/lib"))
import yaml


def run(*args, **kwargs):
    return subprocess.run(args, check=True, capture_output=True, text=True, **kwargs).stdout


def api(path, method="GET", payload=None, authorized=True):
    connection = http.client.HTTPConnection("127.0.0.1", 19092, timeout=10)
    headers = {"Content-Type": "application/json"}
    if authorized:
        headers["Authorization"] = "Bearer " + SECRET
    try:
        connection.request(method, path, json.dumps(payload) if payload else None, headers)
        response = connection.getresponse()
        body = response.read()
        return response.status, json.loads(body) if body else None
    finally:
        connection.close()


def network_state():
    return {family: run("ip", family, "rule", "show") for family in ("-4", "-6")}


def gateway(path, method="GET", body=None):
    connection = http.client.HTTPConnection("localhost", timeout=10)
    connection.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    connection.sock.settimeout(26)
    connection.sock.connect(str(data / "app.sock"))
    try:
        connection.request(method, "/app/skyward" + path, body,
                           {"X-Trim-Isadmin": "true", "Content-Type": "text/plain"})
        response = connection.getresponse()
        return response.status, response.read()
    finally:
        connection.close()


def check_off():
    assert not json.loads(gateway('/api/status')[1])['core']
    assert not (data / 'core.pid').exists()
    assert network_state() == before
    run('bash', main, 'status', env=environment)
    for port in (7892, 19092, 1055):
        with socket.socket() as client:
            assert client.connect_ex(('127.0.0.1', port)) != 0, port


def check_runtime():
    status, config = api("/configs")
    assert status == 200 and config["tun"]["enable"], config
    assert config['interface-name'] == 'eth0'
    assert 'interfaceNameMode' not in config
    assert config['tun']['mtu'] == 1400
    assert config['tun']['udp-timeout'] == 45
    assert config['tun']['exclude-src-port'] == [3478, 5349]
    assert config['tun']['exclude-dst-port'] == [19302]
    device = config["tun"]["device"]
    addresses = json.loads(run("ip", "-j", "address", "show", "dev", device))[0]["addr_info"]
    assert any(address["family"] == "inet" for address in addresses), addresses
    assert any(address["family"] == "inet6" and address["scope"] != "link"
               for address in addresses), addresses
    assert device in run("ip", "-4", "route", "get", "8.8.8.8")
    assert device in run("ip", "-6", "route", "get", "2606:4700:4700::1111")
    for address in ("192.168.31.1", "10.0.0.1", "169.254.1.1", "224.0.0.1"):
        assert device not in run("ip", "-4", "route", "get", address), address
    for address in ("::1", "fe80::1", "fc00::1", "ff02::1"):
        assert device not in run("ip", "-6", "route", "get", address), address
    assert "dev eth0" in run("ip", "-4", "route", "get", "8.8.8.8",
                             "from", "172.17.0.2", "iif", "docker0")
    assert "dev eth0" in run("ip", "-6", "route", "get", "2606:4700:4700::1111",
                             "from", "fd00:17::2", "iif", "docker0")
    assert api("/version", authorized=False)[0] == 401
    status, body = gateway("/api/status")
    assert status == 200 and json.loads(body)["core"], body
    for name, capabilities in (("core", 0x1000), ("web", 0)):
        pid = (data / (name + ".pid")).read_text().strip()
        process = Path("/proc") / pid
        fields = dict(line.split(":", 1) for line in (process / "status").read_text().splitlines()
                      if ":" in line)
        assert set(fields["Uid"].split()) == {str(account.pw_uid)}, fields["Uid"]
        for key in ("CapEff", "CapPrm", "CapBnd", "CapAmb"):
            assert int(fields[key], 16) == capabilities, (name, key, fields[key])
        assert fields["NoNewPrivs"].strip() == "1"
        if name == "core":
            assert (process / "exe").resolve() == (app / "core/mihomo").resolve()
    print("Runtime: host IPv4/IPv6, private bypass, Docker bypass, auth and privileges passed")


if os.geteuid() != 0 or os.readlink("/proc/self/ns/net") == os.readlink("/proc/1/ns/net"):
    raise RuntimeError("Run this check as root in a fresh network namespace in CI")

account = pwd.getpwnam("skyward-fnos-ci")
run("ip", "link", "set", "lo", "up")
for name, ipv4, ipv6 in (("eth0", "192.168.31.58/24", "2001:db8:31::58/64"),
                         ("docker0", "172.17.0.1/16", "fd00:17::1/64")):
    run("ip", "link", "add", name, "type", "dummy")
    run("ip", "link", "set", name, "up")
    run("ip", "address", "add", ipv4, "dev", name)
    run("ip", "-6", "address", "add", ipv6, "dev", name, "nodad")
run("ip", "route", "add", "default", "via", "192.168.31.1", "dev", "eth0")
run("ip", "-6", "route", "add", "default", "via", "2001:db8:31::1", "dev", "eth0")
run("ip", "rule", "add", "pref", "14", "from", "192.168.31.58", "table", "14")
run("ip", "route", "add", "table", "14", "192.168.31.0/24", "dev", "eth0")
before = network_state()
resolver_before = Path("/etc/resolv.conf").read_bytes()

with tempfile.TemporaryDirectory(prefix="skyward-fnos-runtime-") as directory:
    temporary = Path(directory)
    temporary.chmod(0o755)
    app = temporary / "app"
    shutil.copytree(ROOT / "fnos/app", app)
    data = temporary / "data"
    data.mkdir(mode=0o700)
    os.chown(data, account.pw_uid, account.pw_gid)
    (data / 'network.json').write_text(json.dumps({
        'interfaceNameMode': 'custom',
        'interfaceName': 'eth0',
        'tunOverride': {
            'mtu': 1400,
            'udp-timeout': 45,
            'exclude-src-port': [3478, 5349],
            'exclude-dst-port': [19302],
        },
    }))
    os.chown(data / 'network.json', account.pw_uid, account.pw_gid)
    upgrade = temporary / "upgrade"
    upgrade.mkdir(mode=0o700)
    environment = dict(os.environ, TRIM_APPDEST=str(app), TRIM_PKGVAR=str(data),
                       TRIM_USERNAME=account.pw_name, TRIM_TEMP_UPGRADE_FOLDER=str(upgrade),
                       TRIM_TEMP_LOGFILE=str(temporary / "error.log"),
                       NO_PROXY="127.0.0.1,localhost")
    main = str(ROOT / "fnos/cmd/main")
    try:
        run("bash", main, "start", env=environment, timeout=20)
        SECRET = (data / "controller.secret").read_text().strip()
        control_pid = (data / 'control.pid').read_text()
        run('bash', main, 'start', env=environment, timeout=20)
        assert (data / 'control.pid').read_text() == control_pid
        with socket.socket() as occupied:
            occupied.bind(('127.0.0.1', 7892))
            occupied.listen()
            assert gateway('/api/core/start', 'POST')[0] == 503
        check_off()
        assert gateway('/api/config', 'POST', gateway('/api/config')[1])[0] == 204
        assert gateway('/api/tun', 'POST', '{"enable":false}')[0] == 204
        check_off()
        assert gateway('/api/core/start', 'POST')[0] == 204
        assert not api('/configs')[1]['tun']['enable']
        assert gateway('/mihomo/configs', 'PATCH', '{"mode":"global"}')[0] == 204
        assert network_state() == before
        assert gateway('/api/tun', 'POST', '{"enable":true}')[0] == 204
        assert api('/configs')[1]['mode'] == 'global'
        assert gateway('/mihomo/configs', 'PATCH', '{"mode":"rule"}')[0] == 204
        check_runtime()
        assert gateway('/api/tun', 'POST', '{"enable":false}')[0] == 204
        assert network_state() == before
        with socket.create_connection(('127.0.0.1', 7892), timeout=2):
            pass
        assert gateway('/api/tun', 'POST', '{"enable":true}')[0] == 204
        check_runtime()
        assert gateway('/api/core/stop', 'POST')[0] == 204
        check_off()
        assert gateway('/api/core/start', 'POST')[0] == 204
        check_runtime()
        config = yaml.safe_load((data / "config.yaml").read_text())
        config["mixed-port"] = 7893
        config["tun"]["include-interface"] = ["docker0"]
        status, body = gateway("/api/config", "POST", yaml.safe_dump(config))
        assert status == 204, body
        check_runtime()
        run("bash", main, "stop", env=environment, timeout=30)
        assert network_state() == before, "Stopping did not restore policy routing"
        assert Path("/etc/resolv.conf").read_bytes() == resolver_before
        assert not (app / "app.sock").exists()
        assert not (data / "app.sock").exists()

        rules = data / 'ruleset'
        rules.mkdir(exist_ok=True)
        sample = rules / 'retained.list'
        sample.write_text('example.org')
        for item in (data / 'controller.secret', data / 'config.yaml', rules, sample):
            os.chown(item, 0, 0)
            item.chmod(0o700 if item.is_dir() else 0o600)
        run('bash', main, 'start', env=environment, timeout=20)
        check_off()
        assert gateway('/api/core/start', 'POST')[0] == 204
        assert (data / 'controller.secret').read_text().strip() == SECRET
        assert api('/configs')[1]['mode'] == 'rule'
        assert sample.stat().st_uid == account.pw_uid
        check_runtime()
        run('bash', main, 'stop', env=environment, timeout=30)
        assert network_state() == before

        run("bash", str(ROOT / "fnos/cmd/upgrade_init"), env=environment)
        recovered = temporary / "recovered"
        recovered.mkdir(mode=0o700)
        os.chown(recovered, account.pw_uid, account.pw_gid)
        run("bash", str(ROOT / "fnos/cmd/upgrade_callback"),
            env=dict(environment, TRIM_PKGVAR=str(recovered)))
        for name in ("config.yaml", "controller.secret"):
            assert (data / name).read_bytes() == (recovered / name).read_bytes(), name
        assert not (recovered / "core.pid").exists()
        assert not (recovered / "web.pid").exists()
        print("Lifecycle: reload, stop cleanup and upgrade data retention passed")

        with (temporary / "embedded.log").open("w") as output:
            process = subprocess.Popen(
                ["runuser", "-u", account.pw_name, "--", str(app / "core/mihomo"),
                 "-d", str(data)], stdout=output, stderr=subprocess.STDOUT,
                start_new_session=True,
            )
            try:
                deadline = time.monotonic() + 10
                while True:
                    assert process.poll() is None, "Core exited without -inbound"
                    try:
                        if api("/version")[0] == 200:
                            break
                    except OSError:
                        pass
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Core did not start without -inbound")
                    time.sleep(0.05)
                assert not api("/configs")[1]["tun"]["enable"]
                with socket.socket() as listener:
                    assert listener.connect_ex(("127.0.0.1", 7892)) != 0
                assert network_state() == before
                print("Core without -inbound: incoming proxy listeners and TUN remain closed")
            finally:
                os.killpg(process.pid, 15)
                process.wait(timeout=10)
    except Exception:
        for name in ("error.log", "data/core.log", "data/web.log", "embedded.log"):
            log = temporary / name
            if log.exists():
                print(name, "\n".join(log.read_text(errors="replace").splitlines()[-40:]))
        raise
    finally:
        run("bash", main, "stop", env=environment, timeout=30)
