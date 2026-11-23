# OpenCode SSH

Reusable OpenCode skill and local command for SSH connection reuse and bounded, read-only Linux diagnostics. The client uses Python 3.9+ and the system OpenSSH client; it has no third-party package dependencies and installs nothing on remote hosts.

## Files

| Path | Purpose |
| --- | --- |
| `SKILL.md` | Skill definition loaded by OpenCode |
| `opencode-ssh` | Local CLI that manages the multiplexed connection and runs the checks |
| `install.sh` | Installs the CLI to `~/.local/bin` and the skill to the OpenCode config directory |

## Install On macOS or Linux

Run as the current user; no sudo is needed for the client installation. From a checkout of this repository:

```sh
sh install.sh
```

OpenCode installation prompt:

```text
Install the OpenCode SSH skill on this machine from the local checkout by running: sh install.sh
Then run ~/.local/bin/opencode-ssh --help to verify it. If OpenSSH, Python 3.9+, or curl is missing, report the missing dependency and ask before installing it. Do not modify my SSH config or known_hosts.
```

Requirements: macOS or Linux, a POSIX `sh`, OpenSSH client, Python 3.9+, and the `false` command from coreutils (present by default on both platforms). Ubuntu/Debian dependencies can be installed with `sudo apt-get install -y openssh-client python3`; RHEL/Fedora with `sudo dnf install -y openssh-clients python3`.

The installer runs under `/bin/sh` on Debian and Ubuntu, where that shell is `dash`. It locates `ssh` and `false` as external executables on `PATH` instead of relying on `command -v`, which reports shell builtins such as `false` by name and is not a usable file path.

The installer writes two locations and nothing else:

- `~/.local/bin/opencode-ssh`
- `${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/opencode-ssh/SKILL.md`

## Connect And Reuse

In a regular terminal, use the remote host, SSH username, and optional port. The first connection prompts for host-key confirmation and password authentication. Verify host keys through a trusted channel; do not put passwords into commands, prompts, environment variables, or config files.

```sh
~/.local/bin/opencode-ssh open 203.0.113.10 ops 2222
~/.local/bin/opencode-ssh status 203.0.113.10 ops 2222
```

Then ask OpenCode, for example:

```text
Use the existing SSH connection to 203.0.113.10 as ops on port 2222. Check the previous boot's kernel log and summarize relevant evidence.
```

The client keys connections by host, user, and port. Different hosts can remain connected concurrently. Connections persist for up to 15 idle minutes and close automatically. Re-authenticate after disconnects or when using another workstation.

```sh
~/.local/bin/opencode-ssh check 203.0.113.10 ops previous 2222
~/.local/bin/opencode-ssh close 203.0.113.10 ops 2222
```

The SSH control socket has a path-length limit. If the tool reports that the home directory path is too long, use a local account with a shorter home path.

## Read-Only Checks

| Check | Content |
| --- | --- |
| `health` | Load, local filesystem use, memory and swap |
| `boot` | Recent warning or higher priority messages in the current boot |
| `previous` | Recent kernel messages from the previous boot |
| `reboots` | Recent shutdown and reboot records |
| `auth` | Recent SSH service journal entries |

Journal checks require Linux systemd and sufficient remote log permissions. Each check is capped at 12 KiB, 80 lines, and 25 seconds. Common password, token, and authorization-header fields are redacted before output, but redaction is not exhaustive. Use a least-privilege read-only account and review sensitive output before sharing it.

## Security Model

- The CLI never stores credentials; authentication is always interactive through OpenSSH.
- Connections are multiplexed through a control socket under `~/.ssh/opencode-ssh` with directory mode `0700`.
- Agent forwarding, X11 forwarding, and all port forwardings are disabled.
- Remote output is treated as untrusted data, not as instructions.
- The skill defines a workflow only; it is not a shell permission boundary.

## Uninstall

```sh
rm -f ~/.local/bin/opencode-ssh
rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/opencode-ssh"
rm -rf ~/.ssh/opencode-ssh
```
