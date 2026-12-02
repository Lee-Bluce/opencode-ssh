"""End-to-end test of the Windows persistent session host using a mock ssh.exe.

The mock only speaks our private shell-framing protocol, so this exercises the
real detached `_host` process, the owner-only Named Pipe IPC, liveness pings,
command reuse, and cleanup without needing a reachable SSH server.

Run with:  python tests/test_session_host.py
"""

import importlib.machinery
import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile
import time


def load_module():
    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    path = os.path.join(here, "opencode-ssh")
    loader = importlib.machinery.SourceFileLoader("opencode_ssh", path)
    spec = importlib.util.spec_from_loader("opencode_ssh", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


oc = load_module()
HERE = os.path.dirname(os.path.abspath(__file__))
HOST, USER, PORT = "10.255.255.1", "testuser", 22


def build_mock(bin_dir):
    exe = os.path.join(bin_dir, "ssh.exe")
    src = os.path.join(HERE, "mock_ssh.cs")
    subprocess.run(
        [r"C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe",
         "/nologo", "/target:exe", "/out:" + exe, src],
        check=True, stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT,
    )
    return exe


def fail(msg):
    print("FAIL:", msg)
    raise SystemExit(1)


def cleanup():
    try:
        oc.win_close_command(HOST, USER, PORT)
    except Exception:
        pass
    try:
        oc.win_cleanup(HOST, USER, PORT)
    except Exception:
        pass


def main():
    bin_dir = tempfile.mkdtemp(prefix="ocssh-mock-")
    build_mock(bin_dir)
    os.environ["PATH"] = bin_dir + os.pathsep + os.environ["PATH"]
    assert shutil.which("ssh").lower().startswith(bin_dir.lower()), shutil.which("ssh")

    cleanup()
    print("ok    mock ssh.exe built and first on PATH")

    started, error = oc.win_start_host(
        HOST, USER, PORT, password=None, identity=None, agent=True, added_by_us=False
    )
    if started is None:
        fail(f"session host failed to start: {error}")
    if not oc.win_session_alive(HOST, USER, PORT):
        fail("session not alive after start")
    print("ok    session host started, authenticated, and is alive via IPC ping")

    answer, err = oc.win_request(
        HOST, USER, PORT,
        {"op": "exec", "command": "echo hi", "timeout": 10,
         "max_bytes": 65536, "max_lines": 400},
        timeout=20,
    )
    if err is not None:
        fail(f"exec request error: {err}")
    if not answer.get("ok") or answer.get("status") != 0:
        fail(f"exec did not succeed: {answer}")
    print("ok    exec over the reused session returned ok/status 0")

    rc = oc.win_run_command(HOST, USER, PORT, "echo hi", "exec", 65536, 400, 10)
    if rc != 0:
        fail(f"win_run_command returned {rc}")
    print("ok    win_run_command formatted output and returned 0")

    rc = oc.win_status_command(HOST, USER, PORT)
    if rc != 0:
        fail(f"status returned {rc}")
    print("ok    status reports the live session")

    rc = oc.win_close_command(HOST, USER, PORT)
    if rc != 0:
        fail(f"close returned {rc}")
    if oc.win_session_alive(HOST, USER, PORT):
        fail("session still alive after close")
    if oc.session_file(HOST, USER, PORT).exists():
        fail("session state file not removed after close")
    print("ok    close stopped the host and cleaned session state")

    # auth-failure path: mock reports permission denied -> EXIT_AUTH
    os.environ["MOCK_SSH_FAIL"] = "1"
    started, error = oc.win_start_host(
        HOST, USER, PORT, password=None, identity=None, agent=True, added_by_us=False
    )
    os.environ.pop("MOCK_SSH_FAIL", None)
    if started is not None:
        fail("session should not start when mock denies auth")
    if int(error.get("code", 0)) != oc.EXIT_AUTH:
        fail(f"expected EXIT_AUTH ({oc.EXIT_AUTH}), got {error}")
    print("ok    auth failure maps to EXIT_AUTH and leaves no session")

    # Full connect command wiring (password mode), with network/host-key
    # functions stubbed so only the command flow is under test.
    import types
    saved = {name: getattr(oc, name) for name in (
        "tcp_probe", "read_password", "known_hosts_present",
        "recorded_fingerprint", "load_hosts", "save_hosts",
        "forget_host_key", "probe_fingerprints",
    )}
    oc.tcp_probe = lambda *a: True
    oc.read_password = lambda: "pw"
    oc.known_hosts_present = lambda *a: True
    oc.recorded_fingerprint = lambda *a: None
    oc.load_hosts = lambda: {}
    oc.save_hosts = lambda h: None
    oc.forget_host_key = lambda *a: None
    oc.probe_fingerprints = lambda *a: set()
    try:
        args = types.SimpleNamespace(
            host=HOST, user=USER, port=PORT, identity=None, agent=False,
            new_password=False, replace_host_key=False,
        )
        rc = oc.win_connect_command(args)
        if rc != 0:
            fail(f"win_connect_command returned {rc}")
        if not oc.win_session_alive(HOST, USER, PORT):
            fail("connect command did not leave a live session")
        print("ok    connect command authenticates once and reuses session")
    finally:
        for name, value in saved.items():
            setattr(oc, name, value)

    cleanup()
    shutil.rmtree(bin_dir, ignore_errors=True)
    print("\nall session-host integration checks passed")


if __name__ == "__main__":
    try:
        main()
    finally:
        cleanup()
