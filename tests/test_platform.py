"""Platform-logic tests for opencode-ssh.

These run without a reachable SSH server. They validate the parts of the
Windows port that do not require a live remote: command framing, the bounded
stream reader, the owner-only password pipe, the session IPC round-trip,
argument validation, and output redaction.

Run with:  python tests/test_platform.py
"""

import importlib.machinery
import importlib.util
import os
import threading
import time
import traceback


def load_module():
    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    path = os.path.join(here, "opencode-ssh")
    loader = importlib.machinery.SourceFileLoader("opencode_ssh", path)
    spec = importlib.util.spec_from_loader("opencode_ssh", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


oc = load_module()

RESULTS = []


def check(name):
    def wrap(fn):
        RESULTS.append((name, fn))
        return fn
    return wrap


@check("arg validation")
def _():
    assert oc.host_arg("172.18.0.9") == "172.18.0.9"
    assert oc.host_arg("example.com") == "example.com"
    for bad in ("-oProxyCommand=x", "bad_host", "a..b", ""):
        try:
            oc.host_arg(bad)
        except Exception:
            pass
        else:
            raise AssertionError(f"host should reject {bad!r}")
    assert oc.user_arg("root") == "root"
    for bad in ("bad user", "a;b", "-x"):
        try:
            oc.user_arg(bad)
        except Exception:
            pass
        else:
            raise AssertionError(f"user should reject {bad!r}")
    assert oc.port_arg("22") == 22
    for bad in ("0", "70000", "x"):
        try:
            oc.port_arg(bad)
        except Exception:
            pass
        else:
            raise AssertionError(f"port should reject {bad!r}")


@check("target key stable and scoped")
def _():
    a = oc.target_key("h", "u", 22)
    assert a == oc.target_key("h", "u", 22)
    assert a != oc.target_key("h", "u", 23)
    assert a != oc.target_key("h2", "u", 22)


@check("shell_quote escapes single quotes")
def _():
    assert oc.shell_quote("echo hi") == "'echo hi'"
    assert oc.shell_quote("a'b") == "'a'\\''b'"


@check("remote_wrapper frames with marker and timeout")
def _():
    token = "0123456789abcdef"
    marker = oc.marker_text(token)
    text = oc.remote_wrapper("echo 'x y'", token, 12)
    assert text.count(marker) == 2
    assert "timeout -s KILL 12" in text
    assert text.rstrip().endswith("$__oc\"") or "__oc=$?" in text
    assert text.endswith("\n")


@check("stream reader: normal output and status")
def _():
    r, w = os.pipe()
    reader = oc.ShellReader(os.fdopen(r, "rb", buffering=0))
    token = "abcd"
    marker = oc.marker_text(token)
    # command output "line1\nline2\n" plus the framing newline before the marker
    os.write(w, b"line1\nline2\n\n" + marker.encode() + b" 0 " + marker.encode() + b"\n")
    os.close(w)
    res = reader.read_until(token, 5, 4096, 80)
    assert res["found"] and not res["timed_out"] and not res["dead"], res
    assert res["status"] == 0, res
    assert res["output"] == b"line1\nline2\n", res["output"]


@check("stream reader: nonzero status")
def _():
    r, w = os.pipe()
    reader = oc.ShellReader(os.fdopen(r, "rb", buffering=0))
    token = "beef"
    marker = oc.marker_text(token)
    os.write(w, marker.encode() + b" 137 " + marker.encode() + b"\n")
    os.close(w)
    res = reader.read_until(token, 5, 4096, 80)
    assert res["found"] and res["status"] == 137, res


@check("stream reader: output truncates but stays in sync")
def _():
    r, w = os.pipe()
    reader = oc.ShellReader(os.fdopen(r, "rb", buffering=0))
    token = "cafe"
    marker = oc.marker_text(token)
    big = b"x" * 5000 + b"\n"
    payload = big + b"\n" + marker.encode() + b" 0 " + marker.encode() + b"\n"
    t = threading.Thread(target=lambda: (os.write(w, payload), os.close(w)))
    t.start()
    res = reader.read_until(token, 5, 100, 80)
    t.join()
    assert res["found"] and res["status"] == 0
    assert res["truncated"] is True
    assert len(res["output"]) <= 100


@check("stream reader: EOF before marker marks dead")
def _():
    r, w = os.pipe()
    reader = oc.ShellReader(os.fdopen(r, "rb", buffering=0))
    os.write(w, b"partial")
    os.close(w)
    res = reader.read_until("nope", 5, 4096, 80)
    assert not res["found"] and res["dead"], res


@check("password pipe + askpass.exe round-trip")
def _():
    import subprocess
    if not oc.ASKPASS_EXE.is_file():
        raise AssertionError(f"askpass.exe missing at {oc.ASKPASS_EXE}")
    name = oc.new_pipe_name()
    ready = threading.Event()
    threading.Thread(
        target=oc.serve_password_once, args=(name, "s3cr3t-Pa55", ready), daemon=True
    ).start()
    assert ready.wait(5), "pipe was not created"
    env = dict(os.environ)
    env["OPENCODE_SSH_ASKPASS_PIPE"] = name
    proc = subprocess.run(
        [str(oc.ASKPASS_EXE)], env=env,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=20,
    )
    assert proc.returncode == 0, proc.stderr
    assert proc.stdout == b"s3cr3t-Pa55\n", proc.stdout


@check("session IPC: authenticated request round-trip")
def _():
    from multiprocessing.connection import Listener
    authkey = b"k" * 32
    address = r"\\.\pipe\\" + oc.new_pipe_name()
    listener = Listener(address, family="AF_PIPE", authkey=authkey)
    try:
        def server():
            conn = listener.accept()
            request = conn.recv()
            conn.send({"ok": True, "echo": request})
            conn.close()
        threading.Thread(target=server, daemon=True).start()
        answer, error = oc.pipe_request(address, authkey, {"op": "ping"}, timeout=5)
        assert error is None, error
        assert answer["ok"] and answer["echo"]["op"] == "ping", answer
    finally:
        listener.close()


@check("session IPC: wrong authkey rejected")
def _():
    from multiprocessing.connection import Listener
    address = r"\\.\pipe\\" + oc.new_pipe_name()
    listener = Listener(address, family="AF_PIPE", authkey=b"a" * 32)
    try:
        answer, error = oc.pipe_request(address, b"b" * 32, {"op": "ping"}, timeout=5)
        assert answer is None and error is not None, (answer, error)
    finally:
        listener.close()


@check("process_is_alive for self and bogus pid")
def _():
    assert oc.process_is_alive(os.getpid()) is True
    assert oc.process_is_alive(999999999) is False


@check("output redaction and control-char stripping")
def _():
    raw = b"Authorization: Bearer abc\npassword = hunter2\nok\x00line\n"
    text = oc.sanitized_output(raw)
    assert "abc" not in text and "hunter2" not in text
    assert "\x00" not in text
    assert "[REDACTED]" in text


@check("check commands stay in read-only allowlist")
def _():
    seen = {k: oc.check_command(k) for k in oc.CHECKS}
    assert "df -h" in seen["health"]
    for value in seen.values():
        lowered = value.lower()
        assert "rm " not in lowered and "mkfs" not in lowered and ">" not in value


@check("every subprocess call suppresses the Windows console window")
def _():
    import ast

    if oc.IS_WINDOWS:
        assert oc.WIN_NO_WINDOW == 0x08000000
        assert oc.no_console() == {"creationflags": 0x08000000}
    else:
        assert oc.no_console() == {}

    source = open(oc.__file__, encoding="utf-8").read()
    tree = ast.parse(source)
    for node in ast.walk(tree):
        if not (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)):
            continue
        func = node.func
        if not (isinstance(func.value, ast.Name) and func.value.id == "subprocess"):
            continue
        if func.attr not in ("run", "Popen", "check_output", "call"):
            continue
        has_flags = any(k.arg == "creationflags" for k in node.keywords)
        has_helper = any(k.arg is None for k in node.keywords)
        assert has_flags or has_helper, f"subprocess.{func.attr} at line {node.lineno} may open a console"


def main():
    passed = 0
    failed = 0
    for name, fn in RESULTS:
        try:
            fn()
        except Exception:
            failed += 1
            print(f"FAIL  {name}")
            traceback.print_exc()
        else:
            passed += 1
            print(f"ok    {name}")
    print(f"\n{passed} passed, {failed} failed")
    raise SystemExit(1 if failed else 0)


if __name__ == "__main__":
    main()
