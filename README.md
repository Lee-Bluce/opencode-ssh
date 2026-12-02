[English](README.md) | [简体中文](README.zh-CN.md)

# OpenCode SSH

### One login. Many commands. Three platforms.

Give your OpenCode agent a repeatable SSH workflow: **authenticate once, reuse the connection, and stop retrying blindly.** Inspect load, read logs, and investigate services without a fresh login for every command.

**macOS · Linux · Windows 10+** | **Password · Private key · SSH agent** | **System OpenSSH · Python standard library**

No `sshpass`. No `expect`. No Python packages to install. No agent or daemon to deploy on the remote host.

## Why This Exists

| The friction | What OpenCode SSH provides |
| --- | --- |
| Every diagnostic command starts another SSH login | One authenticated connection reused by `exec` and `check` |
| Agents retry rejected passwords without a clear stopping point | TCP preflight, local attempt limits, and explicit exit codes |
| Windows OpenSSH cannot use `ControlMaster` | A native Windows session helper; no WSL required |
| Each session invents its own SSH command and quoting | A skill-defined workflow with the same public commands on all platforms |
| Routine troubleshooting produces too much output | Bounded checks for health, boot, reboots, and authentication logs |

```text
status → connect once → check / exec → check / exec → close
                         └──── same authenticated connection ────┘
```

Useful for recurring server health checks, incident triage, and remote administration with a coding agent. If it removes a repeated login from your workflow, **star the repository** to keep it handy.

**Start here:** [Install](#install-in-one-command) · [Connect](#connect-and-reuse) · [Windows architecture](#windows) · [Compatibility](#requirements-and-compatibility) · [Security](#security-model)

Platform details and compatibility limits are in [Requirements And Compatibility](#requirements-and-compatibility).

## Install In One Command

### macOS / Linux

Pick either form. Both install to `~/.local/bin/opencode-ssh` and `${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/opencode-ssh/`, and both are safe to re-run.

With git:

```sh
git clone https://github.com/Lee-Bluce/opencode-ssh.git && sh opencode-ssh/install.sh
```

Without git (downloads the current `main` archive from GitHub):

```sh
tmp=$(mktemp -d) && curl -fsSL https://codeload.github.com/Lee-Bluce/opencode-ssh/tar.gz/refs/heads/main | tar -xz -C "$tmp" && sh "$tmp/opencode-ssh-main/install.sh" && rm -rf "$tmp"
```

Verify:

```sh
~/.local/bin/opencode-ssh --help
```

If `~/.local/bin` is not on `PATH`, either add it or call the command by its full path.

### Installing on Windows

On Windows the installer is a PowerShell script and installs to your user profile only (no admin). It does not touch `PATH`, profiles, `ssh_config`, `known_hosts`, OpenCode permissions, or other skills, and it does not install Python, Git, WSL, or Windows features for you.

```powershell
git clone https://github.com/Lee-Bluce/opencode-ssh.git; powershell -NoProfile -ExecutionPolicy Bypass -File .\opencode-ssh\install.ps1
```

Without git, download `https://codeload.github.com/Lee-Bluce/opencode-ssh/zip/refs/heads/main`, extract it, then from that folder run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

It installs the CLI and launcher to `%LOCALAPPDATA%\Programs\opencode-ssh\`, the skill to `%USERPROFILE%\.config\opencode\skills\opencode-ssh\`, and builds the native password helper `askpass.exe` from `askpass.cs` with the .NET Framework compiler (`csc.exe`) that ships with Windows. Verify:

```powershell
& "$env:LOCALAPPDATA\Programs\opencode-ssh\opencode-ssh.cmd" --help
```

Preflight stops before writing anything if Windows 10+ is not detected, or if Python 3.9+, the OpenSSH client (`ssh.exe`, `ssh-keygen.exe`, `ssh-keyscan.exe`), or `csc.exe` is missing. Enable the "OpenSSH Client" optional feature if `ssh.exe` is absent.

## AI-Assisted Install

Paste the block below into a coding agent. It is intentionally self-contained so the agent does not need this page for context.

```text
Install the OpenCode SSH skill on this machine from the public GitHub repository
https://github.com/Lee-Bluce/opencode-ssh.

Steps:
1. Detect the platform. On macOS or Linux confirm a POSIX shell, the OpenSSH
   client (ssh), Python 3.9 or newer, and coreutils false are available; on
   Windows confirm Windows 10+, Python 3.9+, the OpenSSH Client feature
   (ssh.exe, ssh-keygen.exe, ssh-keyscan.exe), and the .NET Framework csc.exe.
2. Clone the repository to a temporary directory, or download the matching
   archive from https://codeload.github.com/Lee-Bluce/opencode-ssh and extract
   it if git is unavailable.
3. macOS/Linux: run `sh install.sh` from the extracted directory as the current
   user (no sudo). Windows: run,
   `powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1`
   as the current user (no admin).
4. Verify the CLI prints help and report the exit code: macOS/Linux
   `~/.local/bin/opencode-ssh --help`; Windows
   `& "$env:LOCALAPPDATA\Programs\opencode-ssh\opencode-ssh.cmd" --help`.
5. Report the installed CLI path and skill path (macOS/Linux:
   ~/.local/bin/opencode-ssh and
   ${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/opencode-ssh/SKILL.md;
   Windows: %LOCALAPPDATA%\Programs\opencode-ssh\opencode-ssh.cmd and
   %USERPROFILE%\.config\opencode\skills\opencode-ssh\SKILL.md).
6. Remove the temporary directory afterwards.

Constraints:
- If a required tool is missing, report exactly what is missing and ask before
  installing any system package or Windows feature.
- Do not modify my SSH configuration, known_hosts, shell profiles, or any other
  local skill.
- Do not change the repository, commit anything, or push to GitHub.
- Do not authenticate to any remote host and do not store credentials.
```

## Connect And Reuse

The password is read from standard input and handed to OpenSSH through a private IPC channel and an `SSH_ASKPASS` helper. The CLI does not put it in process arguments, environment variables, or credential files. On macOS/Linux the channel is a FIFO in a mode-`0700` directory; on Windows it is an owner-only Named Pipe read by `askpass.exe`.

**Handle secrets locally:** the examples use placeholders. Typing a literal password into a command can leave it in shell history; pasting one into chat leaves it in the conversation. Never share private key contents or key passphrases with an agent. If your local policy disallows password handling by the agent, establish the connection locally or use key authentication.

```sh
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 <<'PW'
your-password
PW
```

On Windows, call the launcher by full path (or add it to `PATH` yourself) and pipe the password on stdin:

```powershell
$cli = "$env:LOCALAPPDATA\Programs\opencode-ssh\opencode-ssh.cmd"
"your-password" | & $cli connect 203.0.113.10 ops 2222
```

For hosts that use SSH keys, choose one of these options instead:

```sh
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 --identity "$HOME/.ssh/my_key"
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 --agent
```

`--identity` (`-i`) selects a local key. For an encrypted key, unlock it locally with `ssh-add /path/to/key` and use `--agent`; the OpenCode process must have access to the agent via `SSH_AUTH_SOCK`. Key authentication is non-interactive, does not read stdin or fall back to passwords, and does not use the password attempt counter. `KEY_AUTH_FAILED` (exit `14`) means to check the key, agent, or server authorization before retrying.

After either login method, the same commands reuse the existing connection:

```sh
~/.local/bin/opencode-ssh status 203.0.113.10 ops 2222
~/.local/bin/opencode-ssh exec   203.0.113.10 ops 'hostname; uptime' 2222
~/.local/bin/opencode-ssh check  203.0.113.10 ops health 2222
~/.local/bin/opencode-ssh close  203.0.113.10 ops 2222
```

The client keys connections by host, user, and port. Different hosts can stay connected concurrently. Connections persist for up to 15 idle minutes; when one expires it is cleaned up together with the host key it added, and the next command needs one new `connect`.

Calling `connect` while a connection is alive returns immediately and does not read the password, so repeated `connect` calls never cause repeated password prompts.

## TCP Preflight And Attempt Limits

`connect` probes the TCP port before authenticating a new connection. An unreachable port returns exit `10` without using an authentication attempt.

Password attempts are counted locally per host, user, and port in `~/.cache/opencode-ssh/attempts.json`:

| Situation | Behaviour |
| --- | --- |
| First failure | Reported, exit `14` |
| Second failure | Reported with a request to confirm port, password, or login policy |
| Further attempt without `--new-password` | Refused, exit `15` |
| One final attempt after the user supplies a corrected password | `connect ... --new-password` |
| That final attempt fails | Locked, exit `15`, until the user confirms and runs `reset` |

OpenSSH itself is limited to `NumberOfPasswordPrompts=1`, so a single `connect` cannot submit the password more than once.

Repeated failures can make a server block the source IP. If the port suddenly stops responding after failures, that is a likely cause, not necessarily a wrong port.

## Host Keys And Cleanup

First contact is accepted and recorded automatically (`accept-new`).

When the connection ends — either 15 idle minutes or an explicit `close` — the CLI removes the host key it added to `known_hosts` and clears the session state. The local `hosts.json` retains the fingerprint plus host, username, port, and cleanup metadata; it is not an anonymous record. OpenSSH's removal tool may also leave a `known_hosts.old` backup. On Windows the cache lives under `%LOCALAPPDATA%\opencode-ssh\`.

On the next connection, the offered fingerprint is compared with the locally stored fingerprint before any password is sent:

| Result | Behaviour |
| --- | --- |
| Matches, or nothing stored | Connect proceeds normally |
| Different | Stop with exit `11`, print both fingerprints, and ask the user to confirm |

After the user confirms the change is legitimate:

```sh
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 --replace-host-key
```

Entries already present in `known_hosts` before the CLI ran are left alone; only entries the CLI added are removed.

Cleanup does not wait for your next command: `connect` starts a small detached helper that watches the session and removes the key as soon as the connection ends. If that helper is lost (reboot, sleep, killed), the next `status`, `exec`, `check`, or `connect` sweeps the dead session and removes the key then.

Fingerprint comparison uses `ssh-keyscan`, falling back to a real host-key handshake when a server refuses raw probes. If the fingerprint cannot be obtained at all, the session is not blocked on that account; the comparison simply cannot be made.

## Read-Only Checks

| Check | Content |
| --- | --- |
| `health` | Load, local filesystem use, memory and swap |
| `boot` | Recent warning or higher priority messages in the current boot |
| `previous` | Recent kernel messages from the previous boot |
| `reboots` | Recent shutdown and reboot records |
| `auth` | Recent SSH service journal entries |

Journal checks require Linux systemd and sufficient remote log permissions. `check` output is capped at 12 KiB, 80 lines, and 25 seconds. `exec` output is capped at 64 KiB, 400 lines, and 60 seconds. Common password, token, and authorization-header fields are redacted before output, but redaction is not exhaustive.

## Make It The Default SSH Path

Skill auto-loading is best-effort, so pair it with a persistent rule. Add this to `~/.config/opencode/AGENTS.md` for every project, or to a project `AGENTS.md`:

```text
## SSH access policy
`~/.local/bin/opencode-ssh` is the default way to reach remote hosts.
Never use sshpass. Before any ssh, scp, or sftp command, load the opencode-ssh skill.
Run `status` first; only when it reports UNAVAILABLE run `connect HOST USER [PORT]`
using the user's chosen method: password on stdin, --identity PATH, or --agent.
Never retry a rejected password more than the CLI allows.
```

Optionally gate the direct tools in `~/.config/opencode/opencode.jsonc`, so bypassing the skill always needs confirmation:

```jsonc
"permissions": [
  { "action": "bash",  "resource": "*ssh *",         "effect": "ask" },
  { "action": "bash",  "resource": "*scp *",         "effect": "ask" },
  { "action": "bash",  "resource": "*sftp *",        "effect": "ask" },
  { "action": "bash",  "resource": "*sshpass*",      "effect": "deny" },
  { "action": "bash",  "resource": "*opencode-ssh*", "effect": "allow" },
  { "action": "shell", "resource": "*ssh *",         "effect": "ask" },
  { "action": "shell", "resource": "*scp *",         "effect": "ask" },
  { "action": "shell", "resource": "*sftp *",        "effect": "ask" },
  { "action": "shell", "resource": "*sshpass*",      "effect": "deny" },
  { "action": "shell", "resource": "*opencode-ssh*", "effect": "allow" }
]
```

Notes that matter in practice:

- The shell tool's permission action name depends on the build: some versions (e.g. 2.3.x) evaluate it as `bash`, newer ones as `shell`. Keeping both rule sets makes this work on either.
- Rules are order-sensitive and the last match wins, so the `opencode-ssh` `allow` lines must stay last.
- Use `*sshpass*` (not `sshpass *`) so it also matches when the command is prefixed.
- On Windows, substitute the launcher path for the CLI name in the policy, e.g. `%LOCALAPPDATA%\Programs\opencode-ssh\opencode-ssh.cmd`; the `*opencode-ssh*` rules still match it.

## Windows

Windows ships an OpenSSH client, but it does not support `ControlMaster`/`ControlPersist` (multiplexing). Rather than fall back to re-prompting for the password on every command, opencode-ssh uses a different reuse mechanism that keeps the same security properties:

- `connect` starts a small detached helper (`opencode-ssh.py _host`) that owns **one** authenticated `ssh.exe`, running a remote `sh` over a single connection.
- Later CLI calls (`status`, `exec`, `check`, `close`) talk to that helper over a private Named Pipe instead of a Unix control socket. The pipe is ACL-restricted to the current user and SYSTEM, and every message is authenticated with a random 256-bit key.
- The password travels: your terminal stdin → the helper's stdin → memory only → the owner-only Named Pipe → `askpass.exe`, which OpenSSH invokes. Only the pipe name is ever placed in an environment variable, and only in the child `ssh.exe` process.
- Every helper process (`ssh.exe`, `ssh-keygen.exe`, `ssh-keyscan.exe`, `ssh-add.exe`) is started with `CREATE_NO_WINDOW`, so no console windows pop up while connecting or running commands.

Nothing else changes. The same attempt limits, TCP preflight (exit `10`), pre-auth host-key change detection (exit `11`), read-only capped checks, redaction, 15-minute idle cleanup, and host-key removal on disconnect all behave as described on this page, with platform-appropriate paths:

| Item | macOS / Linux | Windows |
| --- | --- | --- |
| Reuse mechanism | `ControlMaster` control socket | detached `_host` + Named Pipe |
| State / cache | `~/.cache/opencode-ssh/` | `%LOCALAPPDATA%\opencode-ssh\` |
| Password channel | FIFO in a mode-`0700` directory | owner-only Named Pipe |
| Askpass helper | shell script via `SSH_ASKPASS` | `askpass.exe` via `SSH_ASKPASS` |

Password login uses `SSH_ASKPASS_REQUIRE=force`. This works with the OpenSSH for Windows 9.x builds tested here; if a particular build ignores it, use `--identity` or `--agent` instead, which are non-interactive and do not depend on askpass.

For key login, `--agent` requires the "OpenSSH Authentication Agent" service to be running with your key loaded (`ssh-add`). If the service is disabled, start it once (it is a Windows service, not a system install): `Get-Service ssh-agent | Start-Service`.

The helper is detached, so it survives the CLI process exiting. `close` stops it; otherwise it exits after 15 idle minutes and removes the host key it added. If the machine reboots or the helper is killed, the next `status`/`exec`/`check`/`connect` detects the dead session and cleans up.

## Files

| Path | Purpose |
| --- | --- |
| `SKILL.md` | Skill definition loaded by OpenCode |
| `opencode-ssh` | Local CLI that authenticates once and manages the reused connection |
| `install.sh` | POSIX installer: CLI to `~/.local/bin`, skill to the OpenCode config directory |
| `askpass.cs` | Windows password helper source (no secret in argv/environment) |
| `install.ps1` | Windows installer: CLI/launcher to `%LOCALAPPDATA%\Programs\opencode-ssh`, skill to `%USERPROFILE%\.config\opencode\skills`, builds `askpass.exe` |

## Requirements And Compatibility

| Local platform | Connection reuse | Installer | Validation status |
| --- | --- | --- | --- |
| macOS | OpenSSH `ControlMaster` | `sh install.sh` | Local integration checks; see validation notes below |
| Linux | OpenSSH `ControlMaster` | `sh install.sh` | POSIX backend; not re-tested on a Linux host during this integration |
| Windows 10+ | Persistent `ssh.exe` + private Named Pipe | `install.ps1` | Supplied version tested on Windows by the maintainer; implementation and invocation preserved unchanged |

These are **local client platforms**, not a claim that every remote operating system is supported. The Windows session backend expects remote `sh` and `timeout`; the built-in journal checks target systemd-based Linux hosts. `exec` accepts one non-interactive remote shell command, not file transfer or an interactive terminal.

macOS or Linux: a POSIX `sh`, OpenSSH client, Python 3.9+, and the `false` command from coreutils (present by default on both platforms).

Windows 10 or newer: Python 3.9+, the OpenSSH Client optional feature (`ssh.exe`, `ssh-keygen.exe`, `ssh-keyscan.exe`), and the .NET Framework 4 `csc.exe` that ships with Windows (only to build `askpass.exe`). `install.ps1` checks all of these before writing anything.

```sh
# Debian / Ubuntu
sudo apt-get install -y openssh-client python3
# RHEL / Fedora
sudo dnf install -y openssh-clients python3
```

```powershell
# Windows: enable the OpenSSH client once (admin), then run install.ps1 as your user
Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0
```

`SSH_ASKPASS_REQUIRE=force` needs OpenSSH 8.4 or newer (macOS 12+, Debian 11+, Ubuntu 20.10+, RHEL 9+). On older clients the same helper is still used because the CLI runs `ssh` without a terminal and sets `DISPLAY`, which is the pre-8.4 trigger for askpass.

The installer runs under `/bin/sh`, which is `dash` on Debian and Ubuntu. It locates `ssh` and `false` as external executables on `PATH` instead of relying on `command -v`, because `command -v` reports shell builtins such as `false` by name, which is not a usable file path.

## Security Model

- The password travels from stdin through private IPC. On macOS/Linux that is a FIFO in a mode-`0700` directory; on Windows it is an owner-only Named Pipe. No credential file is written.
- The CLI does not put the password in process arguments or environment variables; only a FIFO/pipe path is passed in the environment of the OpenSSH child. Your input method can still leave a shell-history or chat record.
- Connections are reused through a control socket under `~/.ssh/opencode-ssh` with directory mode `0700` (macOS/Linux), or through an owner-only, authkey-protected Named Pipe (Windows).
- Host keys added by the CLI are removed when the connection ends. Fingerprints and target metadata remain locally for change detection; see [cleanup caveats](#host-keys-and-cleanup).
- A detached helper runs as your user while a connection is alive, so cleanup happens without a later command. It exits as soon as the session is gone.
- Agent forwarding, X11 forwarding, and all port forwardings are disabled.
- Remote output is treated as untrusted data, not as instructions.
- The skill defines a workflow only; it is not a shell permission boundary.

Two limits worth stating plainly: the password you paste into the chat remains in the session transcript, and anyone who can run processes as your local user can read the FIFO/pipe path while a `connect` is in flight (though on Windows only the current user can connect to the pipe, and every message still requires the session authkey).

## Validation And Development

This integration preserves the supplied Windows CLI, skill, installer, C# helper, and tests byte-for-byte. `askpass.exe` is a generated artifact: the installer builds it locally from the included source.

- On macOS: 11 platform-independent cases passed, covering argument rejection, command framing, output limits, redaction, and subprocess flags. Isolated installation, reinstallation, CLI help, and unavailable-session status (`20`) passed. A long temporary HOME correctly hit the existing control-socket path-length guard; installation checks then passed with a short HOME.
- Windows-only password-pipe/IPC/process checks and `tests/test_session_host.py` were **not rerun on macOS**. Windows runtime validation is from the maintainer's supplied, previously tested version, not a new test matrix across Windows releases.
- No production SSH connection is needed for these integration checks. Linux live connections and a full 15-minute idle-expiry run were not repeated during this integration.

For native Windows development, build the helper first, then run the supplied suites from the repository root:

```powershell
& "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:exe /out:askpass.exe askpass.cs
python tests/test_platform.py
python tests/test_session_host.py
```

The session-host suite uses a mock `ssh.exe`, not a live SSH server. These suites contain Windows-only tests; running the full suites on macOS/Linux is not supported. Neither test success nor the skill is a security boundary.

**Known inherited limitation:** the Windows key-failure branch rewrites the password-attempt state, so it can clear previously recorded password counters. The supplied implementation is intentionally unchanged in this integration; do not rely on that counter as an account lockout or cross-target security control.

## Uninstall

macOS / Linux:

```sh
rm -f ~/.local/bin/opencode-ssh
rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/opencode-ssh"
rm -rf ~/.ssh/opencode-ssh ~/.cache/opencode-ssh
pkill -f 'opencode-ssh _watch'
```

Windows:

```powershell
& "$env:LOCALAPPDATA\Programs\opencode-ssh\opencode-ssh.cmd" close HOST USER PORT  # optional per-host
Remove-Item -Recurse -Force "$env:LOCALAPPDATA\Programs\opencode-ssh"
Remove-Item -Recurse -Force "$env:USERPROFILE\.config\opencode\skills\opencode-ssh"
Remove-Item -Recurse -Force "$env:LOCALAPPDATA\opencode-ssh"
Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*opencode-ssh.py*_host*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
```
