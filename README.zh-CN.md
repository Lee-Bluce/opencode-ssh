[English](README.md) | [简体中文](README.zh-CN.md)

# OpenCode SSH

一个 OpenCode skill 加一个本地命令，用于复用已认证的 SSH 连接，并在远端执行有边界、只读的 Linux 诊断。客户端仅依赖 Python 3.9+ 和系统 OpenSSH 客户端，无第三方依赖，不会在远端安装任何东西。

## 一键安装

以下两种方式任选其一，都会安装到 `~/.local/bin/opencode-ssh` 和 `~/.config/opencode/skills/opencode-ssh/`，可重复执行。

使用 git：

```sh
git clone https://github.com/Lee-Bluce/opencode-ssh.git && sh opencode-ssh/install.sh
```

不使用 git（从 GitHub 下载 tar 包）：

```sh
tmp=$(mktemp -d) && curl -fsSL https://codeload.github.com/Lee-Bluce/opencode-ssh/tar.gz/refs/heads/main | tar -xz -C "$tmp" && sh "$tmp/opencode-ssh-main/install.sh" && rm -rf "$tmp"
```

验证：

```sh
~/.local/bin/opencode-ssh --help
```

如果 `~/.local/bin` 不在 `PATH` 中，请将其加入 `PATH`，或使用完整路径调用命令。

## AI 智能安装

把下面的提示词整段粘贴给任意编码 Agent。它是自包含的，Agent 不需要再读本页。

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

## 设为默认 SSH 通道

skill 的自动加载是概率性的，建议再配一条常驻规则。把下面内容加入 `~/.config/opencode/AGENTS.md`（对所有项目生效），或加入某个项目的 `AGENTS.md`：

```text
## SSH access policy
`~/.local/bin/opencode-ssh` is the default way to reach remote hosts.
Before any ssh, sshpass, scp, or sftp command, load the opencode-ssh skill.
If no connection is open, ask the user to run
`~/.local/bin/opencode-ssh open HOST USER [PORT]` in their own terminal.
Fall back to plain ssh only when the CLI is unavailable, and use sshpass only
with explicit approval for that specific command.
```

可选：在 `~/.config/opencode/opencode.jsonc` 中给直连命令加闸，绕过 skill 前必须确认：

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

优先级顺序：`opencode-ssh` → 普通 `ssh`（需说明原因）→ `sshpass`（需逐条明确批准）。

## 文件说明

| 路径 | 用途 |
| --- | --- |
| `SKILL.md` | OpenCode 加载的 skill 定义 |
| `opencode-ssh` | 管理复用连接并执行检查的本地 CLI |
| `install.sh` | 将 CLI 安装到 `~/.local/bin`，将 skill 安装到 OpenCode 配置目录 |

## 连接与复用

在普通终端中使用远端主机、SSH 用户名和可选端口。首次连接会提示确认主机指纹并输入密码。请通过可信渠道核对主机指纹；不要将密码写入命令、提示词、环境变量或配置文件。

```sh
~/.local/bin/opencode-ssh open 203.0.113.10 ops 2222
~/.local/bin/opencode-ssh status 203.0.113.10 ops 2222
```

然后向 OpenCode 提出请求，例如：

```text
使用已建立的 203.0.113.10、用户 ops、端口 2222 的 SSH 连接，检查上一次启动的内核日志并总结相关证据。
```

客户端以主机、用户、端口为键区分连接，不同主机可同时保持连接。连接空闲 15 分钟后自动关闭；断开连接或更换工作站后需要重新认证。

```sh
~/.local/bin/opencode-ssh check 203.0.113.10 ops previous 2222
~/.local/bin/opencode-ssh close 203.0.113.10 ops 2222
```

SSH 控制套接字存在路径长度限制。如果工具提示主目录路径过长，请使用主目录更短的本地账号。

## 只读检查项

| 检查 | 内容 |
| --- | --- |
| `health` | 负载、本地文件系统占用、内存与交换 |
| `boot` | 当前启动中近期 warning 及以上级别的消息 |
| `previous` | 上一次启动的近期内核消息 |
| `reboots` | 近期关机与重启记录 |
| `auth` | 近期 SSH 服务 journal 记录 |

journal 相关检查要求远端为 Linux systemd 且具备足够日志权限。每项检查上限为 12 KiB、80 行、25 秒。常见密码、令牌和 Authorization 头字段会在输出前脱敏，但脱敏并不完备。请使用最小权限的只读账号，并在分享前复核敏感输出。

## 环境要求与兼容性

macOS 或 Linux、POSIX `sh`、OpenSSH 客户端、Python 3.9+，以及 coreutils 提供的 `false` 命令（两个平台默认都有）。

```sh
# Debian / Ubuntu
sudo apt-get install -y openssh-client python3
# RHEL / Fedora
sudo dnf install -y openssh-clients python3
```

安装脚本运行在 `/bin/sh` 下，而 Debian 与 Ubuntu 的 `/bin/sh` 是 `dash`。脚本在 `PATH` 中查找 `ssh` 和 `false` 的真实可执行文件，而不依赖 `command -v`，因为 `command -v` 会把 `false` 这类 shell 内建命令按名称返回，那不是可用的文件路径。

## 安全模型

- CLI 不保存任何凭据，认证始终通过 OpenSSH 交互完成。
- 连接通过 `~/.ssh/opencode-ssh` 下的控制套接字复用，目录权限为 `0700`。
- 禁用 agent 转发、X11 转发和所有端口转发。
- 远端输出视为不可信数据，不作为指令执行。
- skill 只定义工作流，本身不是 shell 权限边界。

## 卸载

```sh
rm -f ~/.local/bin/opencode-ssh
rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/opencode-ssh"
rm -rf ~/.ssh/opencode-ssh
```
