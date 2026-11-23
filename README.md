[English](README.md) | [简体中文](README.zh-CN.md)

# OpenCode SSH

An OpenCode skill plus a local command for reusing authenticated SSH connections and running bounded, read-only Linux diagnostics. The client needs Python 3.9+ and the system OpenSSH client; it has no third-party package dependencies and installs nothing on remote hosts.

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
1. Confirm the machine runs macOS or Linux, and that a POSIX shell, the OpenSSH
   client (ssh), Python 3.9 or newer, and coreutils false are available.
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

## Make It The Default SSH Path

Skill auto-loading is best-effort, so pair it with a persistent rule. Add this to `~/.config/opencode/AGENTS.md` for every project, or to a project `AGENTS.md`:

```text
## SSH access policy
`~/.local/bin/opencode-ssh` is the default way to reach remote hosts.
Before any ssh, sshpass, scp, or sftp command, load the opencode-ssh skill.
If no connection is open, ask the user to run
`~/.local/bin/opencode-ssh open HOST USER [PORT]` in their own terminal.
Fall back to plain ssh only when the CLI is unavailable, and use sshpass only
with explicit approval for that specific command.
```

Optionally gate the direct tools in `~/.config/opencode/opencode.jsonc`, so bypassing the skill always needs confirmation:

```jsonc
"permissions": [
  { "action": "shell", "resource": "sshpass *", "effect": "ask" },
  { "action": "shell", "resource": "ssh *", "effect": "ask" },
  { "action": "shell", "resource": "scp *", "effect": "ask" },
  { "action": "shell", "resource": "sftp *", "effect": "ask" },
  { "action": "shell", "resource": "opencode-ssh *", "effect": "allow" },
  { "action": "shell", "resource": "~/.local/bin/opencode-ssh *", "effect": "allow" }
]
```

Preference order: `opencode-ssh`, then plain `ssh` with a stated reason, then `sshpass` only after explicit approval.

## Files

| Path | Purpose |
| --- | --- |
| `SKILL.md` | Skill definition loaded by OpenCode |
| `opencode-ssh` | Local CLI that manages the multiplexed connection and runs the checks |
| `install.sh` | Installs the CLI to `~/.local/bin` and the skill to the OpenCode config directory |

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

The client keys connections by host, user, and port. Different hosts can stay connected concurrently. Connections persist for up to 15 idle minutes and close automatically. Re-authenticate after disconnects or when using another workstation.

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

## Requirements And Compatibility

macOS or Linux, a POSIX `sh`, OpenSSH client, Python 3.9+, and the `false` command from coreutils (present by default on both platforms).

```sh
# Debian / Ubuntu
sudo apt-get install -y openssh-client python3
# RHEL / Fedora
sudo dnf install -y openssh-clients python3
```

The installer runs under `/bin/sh`, which is `dash` on Debian and Ubuntu. It locates `ssh` and `false` as external executables on `PATH` instead of relying on `command -v`, because `command -v` reports shell builtins such as `false` by name, which is not a usable file path.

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
