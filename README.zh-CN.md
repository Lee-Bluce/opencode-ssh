[English](README.md) | [简体中文](README.zh-CN.md)

# OpenCode SSH

一个 OpenCode skill 加一个本地命令：用系统 OpenSSH 客户端以密码或 SSH 密钥认证一次，之后的命令都复用同一条连接。不用 `sshpass`、不用 `expect`、无第三方依赖、不在远端安装任何东西。

密码是**每个连接用一次**，不是每条命令用一次。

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

## 连接与复用

密码从标准输入读入，经私有 FIFO 和 `SSH_ASKPASS` 助手交给 OpenSSH，随后立即丢弃。密码不会出现在命令参数、环境变量、shell 历史和任何文件中。

```sh
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 <<'PW'
你的密码
PW
```

遇到需要密钥登录的主机时，任选一种方式：

```sh
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 --identity "$HOME/.ssh/my_key"
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 --agent
```

`--identity`（`-i`）指定本地密钥。加密私钥可先在本地运行 `ssh-add /path/to/key` 解锁，再用 `--agent`；OpenCode 进程需通过 `SSH_AUTH_SOCK` 访问该代理。密钥登录不会读标准输入、回退到密码或消耗密码重试次数。遇到 `KEY_AUTH_FAILED`（退出码 `14`），请先检查密钥、代理或服务端的公钥授权。

两种认证方式建立的连接都可以用相同的命令复用：

```sh
~/.local/bin/opencode-ssh status 203.0.113.10 ops 2222
~/.local/bin/opencode-ssh exec   203.0.113.10 ops 'hostname; uptime' 2222
~/.local/bin/opencode-ssh check  203.0.113.10 ops health 2222
~/.local/bin/opencode-ssh close  203.0.113.10 ops 2222
```

客户端以主机、用户、端口为键区分连接，不同主机可同时保持连接。连接空闲 15 分钟后自动过期；过期时会连同它写入的主机指纹一起清理，之后的命令需要重新 `connect` 一次。

连接还活着时再调用 `connect` 会立即返回且**不读取密码**，因此重复调用不会造成重复输入密码。

## TCP 预检与尝试上限

建立新连接时，`connect` 先探测 TCP 端口；端口不通时返回退出码 `10`，不消耗认证次数。

尝试次数按主机、用户、端口记录在 `~/.cache/opencode-ssh/attempts.json`：

| 情形 | 行为 |
| --- | --- |
| 第 1 次失败 | 报告，退出码 `14` |
| 第 2 次失败 | 报告，并要求确认端口、密码或登录方式 |
| 未经 `--new-password` 再次尝试 | 拒绝，退出码 `15` |
| 用户给出修正后的密码 | 允许最后一次：`connect ... --new-password` |
| 最后一次仍失败 | 锁定，退出码 `15`，用户确认后执行 `reset` 才可重新开始 |

OpenSSH 侧限制为 `NumberOfPasswordPrompts=1`，所以单次 `connect` 不可能提交两次密码。

连续失败可能让服务端临时封禁来源 IP。如果端口在失败后突然不通，更可能是封禁，而不一定是端口填错。

## 主机指纹与清理

首次见到的指纹会自动接受并记录（`accept-new`）。

连接结束时（空闲 15 分钟自动过期，或主动 `close`），CLI 会移除它写入 `known_hosts` 的主机指纹、删除套接字、清空会话状态，因此不会长期保留主机身份。只在 `~/.cache/opencode-ssh/hosts.json` 留下一行该指纹的 SHA256 哈希。

下次连接时，会在发送密码之前把服务端提供的指纹与这行哈希比对：

| 结果 | 行为 |
| --- | --- |
| 一致，或本地无记录 | 正常连接 |
| 不一致 | 返回退出码 `11`，同时打印两边指纹，请用户确认 |

用户确认变更合法后：

```sh
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 --replace-host-key
```

在 CLI 运行之前就已存在于 `known_hosts` 的条目不会被删除，只删 CLI 自己添加的条目。

清理不依赖你的下一条命令：`connect` 会启动一个小型后台看护进程，连接一结束就移除指纹。若该进程不存在（重启、休眠、被杀），之后任意一次 `status`、`exec`、`check`、`connect` 都会发现会话已死并当场清理。

指纹比对优先用 `ssh-keyscan`；若服务端拒绝这类探测，则退回一次真实的主机密钥握手来取指纹。若完全取不到指纹，则不做拦截，此时比对无法进行。

## 只读检查

| 检查 | 内容 |
| --- | --- |
| `health` | 负载、本地文件系统占用、内存与交换 |
| `boot` | 当前启动中近期 warning 及以上级别的消息 |
| `previous` | 上一次启动的近期内核消息 |
| `reboots` | 近期关机与重启记录 |
| `auth` | 近期 SSH 服务 journal 记录 |

journal 相关检查要求远端为 Linux systemd 且具备足够日志权限。`check` 输出上限为 12 KiB、80 行、25 秒；`exec` 输出上限为 64 KiB、400 行、60 秒。常见密码、令牌和 Authorization 头字段会在输出前脱敏，但脱敏并不完备。

## 设为默认 SSH 通道

skill 的自动加载是概率性的，建议再配一条常驻规则。把下面内容加入 `~/.config/opencode/AGENTS.md`（对所有项目生效），或加入某个项目的 `AGENTS.md`：

```text
## SSH access policy
`~/.local/bin/opencode-ssh` is the default way to reach remote hosts.
Never use sshpass. Before any ssh, scp, or sftp command, load the opencode-ssh skill.
Run `status` first; only when it reports UNAVAILABLE run `connect HOST USER [PORT]`
using the user's chosen method: password on stdin, --identity PATH, or --agent.
Never retry a rejected password more than the CLI allows.
```

可选：在 `~/.config/opencode/opencode.jsonc` 中给直连命令加闸，绕过 skill 前必须确认：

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

几个关键点：

- shell 工具的权限 action 名随版本不同：部分版本（如 2.3.x）按 `bash` 评估，新版本按 `shell`。两套都保留即可通吃。
- 规则有顺序、最后匹配的胜出，所以 `opencode-ssh` 的 `allow` 行必须放最后。
- 用 `*sshpass*`（而不是 `sshpass *`），这样命令被前缀包裹时也能命中。

## 文件说明

| 路径 | 用途 |
| --- | --- |
| `SKILL.md` | OpenCode 加载的 skill 定义 |
| `opencode-ssh` | 认证一次并管理复用连接的本地 CLI |
| `install.sh` | 将 CLI 安装到 `~/.local/bin`，将 skill 安装到 OpenCode 配置目录 |

## 环境要求与兼容性

macOS 或 Linux、POSIX `sh`、OpenSSH 客户端、Python 3.9+，以及 coreutils 提供的 `false` 命令（两个平台默认都有）。

```sh
# Debian / Ubuntu
sudo apt-get install -y openssh-client python3
# RHEL / Fedora
sudo dnf install -y openssh-clients python3
```

`SSH_ASKPASS_REQUIRE=force` 需要 OpenSSH 8.4 或更高版本（macOS 12+、Debian 11+、Ubuntu 20.10+、RHEL 9+）。更老的客户端同样可用：CLI 在没有终端的情况下运行 `ssh` 并设置 `DISPLAY`，这正是 8.4 之前触发 askpass 的条件。

安装脚本运行在 `/bin/sh` 下，而 Debian 与 Ubuntu 的 `/bin/sh` 是 `dash`。脚本在 `PATH` 中查找 `ssh` 和 `false` 的真实可执行文件，而不依赖 `command -v`，因为 `command -v` 会把 `false` 这类 shell 内建命令按名称返回，那不是可用的文件路径。

## 安全模型

- 密码从 stdin 进入模式为 `0700` 的临时目录中的私有 FIFO，尝试结束即删除。
- 密码不出现在进程参数、环境变量或 shell 历史中；环境里只传一个 FIFO 路径。
- 连接通过 `~/.ssh/opencode-ssh` 下的控制套接字复用，目录权限 `0700`。
- CLI 写入的主机指纹会在连接结束时移除，只保留 SHA256 哈希用于变更检测。
- 连接存活期间会有一个以你的账号运行的后台看护进程，因此无需再执行命令也能完成清理；会话一消失它就退出。
- 禁用 agent 转发、X11 转发和所有端口转发。
- 远端输出视为不可信数据，不作为指令执行。
- skill 只定义工作流，本身不是 shell 权限边界。

两点需要如实说明：你粘贴到对话里的密码会留在会话记录中；在 `connect` 执行期间，能以你的身份运行进程的人可以读到 FIFO 路径。

## 卸载

```sh
rm -f ~/.local/bin/opencode-ssh
rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/opencode-ssh"
rm -rf ~/.ssh/opencode-ssh ~/.cache/opencode-ssh
pkill -f 'opencode-ssh _watch'
```
