import os
from pathlib import Path
import signal
import socket
import subprocess
import time


data = Path(os.environ['TRIM_PKGVAR'])
core = Path(__file__).resolve().parent / 'core'
rust = (core / 'skyward-core').is_file()
binary = core / 'skyward-core' if rust else core / 'mihomo'
pid = data / 'core.pid'
endpoint = data / 'control.sock'
child = None
closing = False


def shutdown(*_):
    global closing
    closing = True


def running():
    global child
    if child is not None and child.poll() is None:
        return True
    child = None
    pid.unlink(missing_ok=True)
    return False


def stop():
    if running():
        child.terminate()
        try:
            child.wait(timeout=6)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()
        running()


def start():
    global child
    if running():
        return True
    for port in (7892, 19092):
        with socket.socket() as check:
            if check.connect_ex(('127.0.0.1', port)) == 0:
                print(f'端口 {port} 已被占用', flush=True)
                return False
    args = [str(binary), '-c', str(data / 'config.yaml'), '-d', str(data)] if rust else \
        [str(binary), '-d', str(data), '-inbound']
    child = subprocess.Popen(args, cwd=data)
    deadline = time.monotonic() + 15
    while not closing and running() and time.monotonic() < deadline:
        try:
            for port in (7892, 19092):
                with socket.create_connection(('127.0.0.1', port), timeout=.3):
                    pass
            if not running() or closing:
                break
            pid.write_text(str(child.pid))
            return True
        except OSError:
            time.sleep(.15)
    stop()
    return False


signal.signal(signal.SIGTERM, shutdown)
os.umask(0o077)
endpoint.unlink(missing_ok=True)
with socket.socket(socket.AF_UNIX) as server:
    server.bind(str(endpoint))
    server.listen(4)
    server.settimeout(.4)
    try:
        while not closing:
            running()
            try:
                conn, _ = server.accept()
            except socket.timeout:
                continue
            with conn:
                conn.settimeout(2)
                try:
                    command = conn.recv(16)
                    if command == b'stop':
                        stop()
                    elif command == b'start' and not closing:
                        if not start():
                            conn.sendall(b'failed')
                            continue
                    else:
                        continue
                    conn.sendall(b'ok')
                except OSError as error:
                    print(error, flush=True)
    finally:
        stop()
        endpoint.unlink(missing_ok=True)
