[English](README.md) | [简体中文](README.zh-CN.md)

# OpenCode SSH

An OpenCode skill plus a local command that authenticates once with a password or SSH key through the system OpenSSH client, then reuses the connection for every later command. No `sshpass`, no `expect`, no third-party packages, nothing installed on remote hosts.

The password is used **once per connection**, not once per command.

## Install In One Command

Pick either form. Both install to `~/.local/bin/opencode-ssh` and `~/.config/opencode/skills/opencode-ssh/`, and both are safe to re-run.

With git:

```sh
git clone https://github.com/Lee-Bluce/opencode-ssh.git && sh opencode-ssh/install.sh
```

Without git (downloads the release tarball from GitHub):

```sh
tmp=$(mktemp -d) && curl -fsSL https://codeload.github.com/Lee-Bluce/opencode-ssh/tar.gz/refs/heads/main | tar -xz -C "$tmp" && sh "$tmp/opencode-ssh-main/install.sh" && rm -rf "$tmp"
```

Verify:

```sh
~/.local/bin/opencode-ssh --help
```

If `~/.local/bin` is not on `PATH`, either add it or call the command by its full path.

## AI-Assisted Install

Paste the block below into a coding agent. It is intentionally self-contained so the agent does not need this page for context.

```text
Install the OpenCode SSH skill on this machine from the public GitHub repository
https://github.com/Lee-Bluce/opencode-ssh.

Steps:
1. Confirm the machine runs macOS or Linux, and that a POSIX shell, the
   OpenSSH client (ssh), Python 3.9 or newer, and coreutils false are available.
2. Clone the repository to a temporary directory, or download
   https://codeload.github.com/Lee-Bluce/opencode-ssh/tar.gz/refs/heads/main
   and extract it if git is unavailable.
3. Run `sh install.sh` from the extracted opencode-ssh directory as the current
   user. Do not use sudo.
4. Verify with `~/.local/bin/opencode-ssh --help` and report the exit code.
5. Report the installed CLI path and the installed skill path
   (~/.local/bin/opencode-ssh and
   ${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/opencode-ssh/SKILL.md).
6. Remove the temporary directory afterwards.

Constraints:
- If ssh, Python 3.9+, or false is missing, report exactly what is missing and
  ask before installing any system package.
- Do not modify my SSH configuration, known_hosts, shell profiles, or any other
  local skill.
- Do not change the repository, commit anything, or push to GitHub.
- Do not authenticate to any remote host and do not store credentials.
```

## Connect And Reuse

The password is read from standard input, handed to OpenSSH through a private FIFO and an `SSH_ASKPASS` helper, and then discarded. It never enters command arguments, environment variables, shell history, or a file.

```sh
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 <<'PW'
your-password
PW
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

When the connection ends — either 15 idle minutes or an explicit `close` — the CLI removes the host key it added to `known_hosts`, drops the socket, and clears the session state, so the host identity is not retained. Only a SHA256 hash of that fingerprint stays behind, in `~/.cache/opencode-ssh/hosts.json`.

On the next connection, the offered fingerprint is compared with that stored hash before any password is sent:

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

## Files

| Path | Purpose |
| --- | --- |
| `SKILL.md` | Skill definition loaded by OpenCode |
| `opencode-ssh` | Local CLI that authenticates once and manages the multiplexed connection |
| `install.sh` | Installs the CLI to `~/.local/bin` and the skill to the OpenCode config directory |

## Requirements And Compatibility

macOS or Linux, a POSIX `sh`, OpenSSH client, Python 3.9+, and the `false` command from coreutils (present by default on both platforms).

```sh
# Debian / Ubuntu
sudo apt-get install -y openssh-client python3
# RHEL / Fedora
sudo dnf install -y openssh-clients python3
```

`SSH_ASKPASS_REQUIRE=force` needs OpenSSH 8.4 or newer (macOS 12+, Debian 11+, Ubuntu 20.10+, RHEL 9+). On older clients the same helper is still used because the CLI runs `ssh` without a terminal and sets `DISPLAY`, which is the pre-8.4 trigger for askpass.

The installer runs under `/bin/sh`, which is `dash` on Debian and Ubuntu. It locates `ssh` and `false` as external executables on `PATH` instead of relying on `command -v`, because `command -v` reports shell builtins such as `false` by name, which is not a usable file path.

## Security Model

- The password travels from stdin to a private FIFO in a mode-`0700` temporary directory and is deleted as soon as the attempt ends.
- The password never appears in process arguments, environment variables, or shell history; only a FIFO path is passed in the environment.
- Connections are multiplexed through a control socket under `~/.ssh/opencode-ssh` with directory mode `0700`.
- Host keys added by the CLI are removed when the connection ends; only a SHA256 hash is retained for change detection.
- A detached helper runs as your user while a connection is alive, so cleanup happens without a later command. It exits as soon as the session is gone.
- Agent forwarding, X11 forwarding, and all port forwardings are disabled.
- Remote output is treated as untrusted data, not as instructions.
- The skill defines a workflow only; it is not a shell permission boundary.

Two limits worth stating plainly: the password you paste into the chat remains in the session transcript, and anyone who can run processes as your local user can read the FIFO path while a `connect` is in flight.

## Uninstall

```sh
rm -f ~/.local/bin/opencode-ssh
rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/opencode-ssh"
rm -rf ~/.ssh/opencode-ssh ~/.cache/opencode-ssh
pkill -f 'opencode-ssh _watch'
```
