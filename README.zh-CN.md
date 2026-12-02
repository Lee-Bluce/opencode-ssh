[English](README.md) | [简体中文](README.zh-CN.md)

# OpenCode SSH

### 一次登录，持续复用。macOS / Linux / Windows 都能用。

给 OpenCode Agent 一条可重复的 SSH 工作流：**只认证一次，后续命令复用连接，遇到失败不盲目重试。** 看负载、查日志、排服务，不必每执行一条命令就重新登录。

**三平台支持** · **密码 / 私钥 / SSH Agent** · **系统 OpenSSH + Python 标准库**

不用 `sshpass`，不用 `expect`，不用安装第三方 Python 包，也不需要在远端部署 Agent 或守护程序。

平台机制与兼容边界见[环境要求与兼容性](#环境要求与兼容性)。

## 解决什么问题

| 常见麻烦 | OpenCode SSH 的做法 |
| --- | --- |
| 查一次负载、读一次日志，就重新认证一次 | `connect` 认证一次，后续 `exec` / `check` 复用连接 |
| Agent 密码错了还一直重试 | TCP 预检、本地失败次数限制、明确的退出码 |
| Windows OpenSSH 不支持 `ControlMaster` | 原生后台会话 + 私有命名管道，无需 WSL |
| 每个会话都重新拼 SSH 参数 | Skill 统一流程，三平台保持相同命令与参数 |
| 排障输出过多、拖慢对话 | 内置有界的负载、启动、重启和认证日志检查 |

```text
status → connect 一次 → check / exec → check / exec → close
                         └──── 复用同一条已认证连接 ────┘
```

适合日常服务器巡检、故障定位和编码 Agent 辅助运维。如果它帮你省掉了反复登录的麻烦，欢迎 **Star 收藏**，下次换机器时直接安装。

**快速入口：** [安装](#一键安装) · [连接使用](#连接与复用) · [Windows 原理](#windows) · [适配说明](#环境要求与兼容性) · [安全模型](#安全模型)

支持 macOS、Linux 和 **Windows**。在 macOS 和 Linux 上，复用依靠 OpenSSH 连接多路复用（`ControlMaster`）。Windows 的 OpenSSH 没有 `ControlMaster`，所以在 Windows 上同一个命令会让一个独立的后台助手保持**一条**已认证的 `ssh.exe` 会话，并通过一个私有的、仅当前用户可访问的命名管道复用它——依然是系统 OpenSSH 客户端，依然只认证一次。详见 [Windows](#windows) 一节。

## 一键安装

### macOS / Linux

以下两种方式任选其一。两者都会安装到 `~/.local/bin/opencode-ssh` 和 `${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/opencode-ssh/`，并且都可以安全地重复执行。

使用 git：

```sh
git clone https://github.com/Lee-Bluce/opencode-ssh.git && sh opencode-ssh/install.sh
```

不使用 git（从 GitHub 下载当前 `main` 分支压缩包）：

```sh
tmp=$(mktemp -d) && curl -fsSL https://codeload.github.com/Lee-Bluce/opencode-ssh/tar.gz/refs/heads/main | tar -xz -C "$tmp" && sh "$tmp/opencode-ssh-main/install.sh" && rm -rf "$tmp"
```

验证：

```sh
~/.local/bin/opencode-ssh --help
```

如果 `~/.local/bin` 不在 `PATH` 中，请把它加入 `PATH`，或使用完整路径调用命令。

### 在 Windows 上安装

在 Windows 上，安装脚本是 PowerShell 脚本，只安装到当前用户（不需要管理员）。它不会修改 `PATH`、配置文件、`ssh_config`、`known_hosts`、OpenCode 权限或其他 skill，也不会替你安装 Python、Git、WSL 或 Windows 功能。

```powershell
git clone https://github.com/Lee-Bluce/opencode-ssh.git; powershell -NoProfile -ExecutionPolicy Bypass -File .\opencode-ssh\install.ps1
```

不使用 git 时，下载 `https://codeload.github.com/Lee-Bluce/opencode-ssh/zip/refs/heads/main`，解压后在该目录中运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

它把 CLI 与启动器安装到 `%LOCALAPPDATA%\Programs\opencode-ssh\`，把 skill 安装到 `%USERPROFILE%\.config\opencode\skills\opencode-ssh\`，并用 Windows 自带的 .NET Framework 编译器（`csc.exe`）从 `askpass.cs` 构建原生密码助手 `askpass.exe`。验证：

```powershell
& "$env:LOCALAPPDATA\Programs\opencode-ssh\opencode-ssh.cmd" --help
```

预检会在写入任何东西之前停止：如果未检测到 Windows 10+，或缺少 Python 3.9+、OpenSSH 客户端（`ssh.exe`、`ssh-keygen.exe`、`ssh-keyscan.exe`）或 `csc.exe`，就不会继续。若缺少 `ssh.exe`，请启用“OpenSSH Client”可选功能。

## AI 辅助安装

把下面的内容整段粘贴给任意编码 Agent。它是自包含的，Agent 不需要再读本页。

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

## 连接与复用

密码从标准输入读入，经私有 IPC 通道和 `SSH_ASKPASS` 助手交给 OpenSSH。CLI 不把密码写入进程参数、环境变量或凭据文件。在 macOS/Linux 上通道是 `0700` 目录中的 FIFO；在 Windows 上是由 `askpass.exe` 读取的私有命名管道。

**请在本地处理敏感信息：** 示例均为占位符。把真实密码直接写进命令可能留下 shell 历史，粘贴到聊天中会留下会话记录。不要向 Agent 提供私钥内容或私钥口令。如果本地策略禁止 Agent 处理密码，请先在本地建立连接，或使用密钥认证。

```sh
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 <<'PW'
your-password
PW
```

在 Windows 上，用完整路径调用启动器（或自行加入 `PATH`），并通过 stdin 传入密码：

```powershell
$cli = "$env:LOCALAPPDATA\Programs\opencode-ssh\opencode-ssh.cmd"
"your-password" | & $cli connect 203.0.113.10 ops 2222
```

对于使用 SSH 密钥的主机，改用下面任意一种方式：

```sh
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 --identity "$HOME/.ssh/my_key"
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 --agent
```

`--identity`（`-i`）指定本地密钥。对于加密私钥，先在本地运行 `ssh-add /path/to/key` 解锁，再使用 `--agent`；OpenCode 进程必须能通过 `SSH_AUTH_SOCK` 访问该代理。密钥认证是非交互的，不读取 stdin、不回退到密码，也不消耗密码重试次数。遇到 `KEY_AUTH_FAILED`（退出码 `14`），请先检查密钥、代理或服务端的公钥授权，再重试。

无论用哪种登录方式，之后的命令都会复用已有连接：

```sh
~/.local/bin/opencode-ssh status 203.0.113.10 ops 2222
~/.local/bin/opencode-ssh exec   203.0.113.10 ops 'hostname; uptime' 2222
~/.local/bin/opencode-ssh check  203.0.113.10 ops health 2222
~/.local/bin/opencode-ssh close  203.0.113.10 ops 2222
```

客户端以主机、用户、端口作为键区分连接，不同主机可以同时保持连接。连接最多空闲保留 15 分钟；过期时会连同它添加的主机指纹一起清理，之后的命令需要重新 `connect` 一次。

连接还活着时调用 `connect` 会立即返回且不读取密码，因此重复调用不会造成重复输入密码。

## TCP 预检与尝试上限

`connect` 在认证新连接之前会先探测 TCP 端口。端口不可达时返回退出码 `10`，且不消耗认证次数。

密码尝试次数在本地按主机、用户、端口记录在 `~/.cache/opencode-ssh/attempts.json`：

| 情形 | 行为 |
| --- | --- |
| 第一次失败 | 报告，退出码 `14` |
| 第二次失败 | 报告，并要求确认端口、密码或登录策略 |
| 未经 `--new-password` 再次尝试 | 拒绝，退出码 `15` |
| 用户给出修正后的密码后允许最后一次尝试 | `connect ... --new-password` |
| 最后一次仍失败 | 锁定，退出码 `15`，直到用户确认并执行 `reset` |

OpenSSH 本身被限制为 `NumberOfPasswordPrompts=1`，所以单次 `connect` 不可能提交两次密码。

连续失败可能让服务端临时封禁来源 IP。如果端口在失败后突然不再响应，这很可能是原因，而不一定是端口填错。

## 主机指纹与清理

首次接触会自动接受并记录（`accept-new`）。

连接结束时（空闲 15 分钟自动过期，或显式执行 `close`），CLI 会移除它添加到 `known_hosts` 的主机指纹，并清空会话状态。本地 `hosts.json` 仍保留指纹、主机、用户名、端口和清理元数据，并非匿名记录；OpenSSH 的移除工具还可能留下 `known_hosts.old` 备份。Windows 缓存位于 `%LOCALAPPDATA%\opencode-ssh\`。

下次连接时，会在发送任何密码之前把服务端提供的指纹与本地记录的指纹比对：

| 结果 | 行为 |
| --- | --- |
| 一致，或本地没有记录 | 正常连接 |
| 不一致 | 以退出码 `11` 停止，打印两边指纹，请用户确认 |

在用户确认该变更是合法的之后：

```sh
~/.local/bin/opencode-ssh connect 203.0.113.10 ops 2222 --replace-host-key
```

CLI 运行之前就已存在于 `known_hosts` 的条目不会被删除，只会移除 CLI 自己添加的条目。

清理不依赖你的下一条命令：`connect` 会启动一个小型独立后台助手，监视会话并在连接一结束时就移除指纹。如果该助手丢失（重启、休眠、被杀），下一次 `status`、`exec`、`check` 或 `connect` 会发现已死的会话并在当时清理。

指纹比对优先使用 `ssh-keyscan`；当服务端拒绝这类探测时，退回一次真实的主机密钥握手来获取指纹。如果完全取不到指纹，则不会因此阻塞会话，只是无法进行比对。

## 只读检查

| 检查 | 内容 |
| --- | --- |
| `health` | 负载、本地文件系统占用、内存与交换 |
| `boot` | 当前启动中警告及以上级别的近期消息 |
| `previous` | 上一次启动的近期内核消息 |
| `reboots` | 近期的关机与重启记录 |
| `auth` | 近期 SSH 服务的 journal 记录 |

journal 相关检查要求远端为 Linux systemd 且具备足够的日志权限。`check` 输出上限为 12 KiB、80 行、25 秒；`exec` 输出上限为 64 KiB、400 行、60 秒。常见的密码、令牌和授权头字段会在输出前脱敏，但脱敏并不完备。

## 设为默认 SSH 通道

Skill 的自动加载是尽力而为的，所以建议再配一条常驻规则。把下面内容加入 `~/.config/opencode/AGENTS.md`（对所有项目生效），或加入某个项目的 `AGENTS.md`：

```text
## SSH access policy
`~/.local/bin/opencode-ssh` is the default way to reach remote hosts.
Never use sshpass. Before any ssh, scp, or sftp command, load the opencode-ssh skill.
Run `status` first; only when it reports UNAVAILABLE run `connect HOST USER [PORT]`
using the user's chosen method: password on stdin, --identity PATH, or --agent.
Never retry a rejected password more than the CLI allows.
```

可选：在 `~/.config/opencode/opencode.jsonc` 中给直连工具加闸，这样绕过 skill 前必须确认：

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

几个在实际使用中需要注意的点：

- shell 工具的权限 action 名随版本不同：部分版本（例如 2.3.x）按 `bash` 评估，新版本按 `shell`。两套规则都保留即可通吃。
- 规则有顺序，最后匹配的胜出，所以 `opencode-ssh` 的 `allow` 行必须放在最后。
- 用 `*sshpass*`（而不是 `sshpass *`），这样命令被前缀包裹时也能命中。
- 在 Windows 上，把策略里的 CLI 名称换成启动器路径，例如 `%LOCALAPPDATA%\Programs\opencode-ssh\opencode-ssh.cmd`；`*opencode-ssh*` 规则依然能匹配它。

## Windows

Windows 自带 OpenSSH 客户端，但它不支持 `ControlMaster`/`ControlPersist`（多路复用）。opencode-ssh 没有退化成“每条命令重新输入密码”，而是换了一种复用机制，同时保持相同的安全属性：

- `connect` 启动一个小型独立助手（`opencode-ssh.py _host`），它通过单条连接持有**一条**已认证的 `ssh.exe`，在远端运行 `sh`。
- 之后的 CLI 调用（`status`、`exec`、`check`、`close`）通过一个私有命名管道与这个助手通信，而不是 Unix 控制套接字。该管道通过 ACL 限定为当前用户和 SYSTEM 可访问，每条消息都用随机 256 位密钥认证。
- 密码的路径：终端 stdin → 助手 stdin → 仅内存 → 仅当前用户的命名管道 → OpenSSH 调用的 `askpass.exe`。只有管道名会进入环境变量，且只出现在子进程 `ssh.exe` 中。
- 所有辅助进程（`ssh.exe`、`ssh-keygen.exe`、`ssh-keyscan.exe`、`ssh-add.exe`）都以 `CREATE_NO_WINDOW` 启动，连接和命令执行期间不会弹出控制台窗口。

其他行为完全不变。相同的尝试上限、TCP 预检（退出码 `10`）、认证前的主机指纹变更检测（退出码 `11`）、带上限的只读检查、脱敏、15 分钟空闲清理、断连时移除主机指纹，都与本页描述一致，只是路径按平台不同：

| 项目 | macOS / Linux | Windows |
| --- | --- | --- |
| 复用机制 | `ControlMaster` 控制套接字 | 独立 `_host` + 命名管道 |
| 状态 / 缓存 | `~/.cache/opencode-ssh/` | `%LOCALAPPDATA%\opencode-ssh\` |
| 密码通道 | `0700` 目录中的 FIFO | 仅当前用户的命名管道 |
| Askpass 助手 | 通过 `SSH_ASKPASS` 的 shell 脚本 | 通过 `SSH_ASKPASS` 的 `askpass.exe` |

密码登录使用 `SSH_ASKPASS_REQUIRE=force`。这里测试的 OpenSSH for Windows 9.x 构建支持它；如果某个特定构建忽略它，请改用 `--identity` 或 `--agent`，它们是非交互的，不依赖 askpass。

密钥登录时，`--agent` 要求“OpenSSH Authentication Agent”服务正在运行且已用 `ssh-add` 载入密钥。若该服务被禁用，请启动一次（它是 Windows 服务，不是系统安装）：`Get-Service ssh-agent | Start-Service`。

助手是独立进程，CLI 退出后仍然存活。`close` 会停止它；否则它会在空闲 15 分钟后退出并移除自己添加的主机指纹。如果机器重启或助手被杀，下一次 `status`/`exec`/`check`/`connect` 会发现会话已死并完成清理。

## 文件说明

| 路径 | 用途 |
| --- | --- |
| `SKILL.md` | OpenCode 加载的 skill 定义 |
| `opencode-ssh` | 认证一次并管理复用连接的本地 CLI |
| `install.sh` | POSIX 安装脚本：CLI 装到 `~/.local/bin`，skill 装到 OpenCode 配置目录 |
| `askpass.cs` | Windows 密码助手源码（密码不进参数和环境） |
| `install.ps1` | Windows 安装脚本：CLI/启动器装到 `%LOCALAPPDATA%\Programs\opencode-ssh`，skill 装到 `%USERPROFILE%\.config\opencode\skills`，并构建 `askpass.exe` |

## 环境要求与兼容性

| 本地平台 | 连接复用方式 | 安装入口 | 验证状态 |
| --- | --- | --- | --- |
| macOS | OpenSSH `ControlMaster` | `sh install.sh` | 本地集成检查，见下方验证说明 |
| Linux | OpenSSH `ControlMaster` | `sh install.sh` | POSIX 后端，本次整合未在 Linux 实机重测 |
| Windows 10+ | 常驻 `ssh.exe` + 私有命名管道 | `install.ps1` | 用户提供版本已在 Windows 实测；实现及调用方式原样保留 |

这里描述的是**运行 CLI 的本地平台**，不代表所有远端系统均受支持。Windows 会话后端要求远端提供 `sh` 和 `timeout`；内置 journal 检查面向 systemd Linux。`exec` 接收一条非交互远端 shell 命令，不是文件传输工具或交互终端。

macOS 或 Linux：POSIX `sh`、OpenSSH 客户端、Python 3.9+，以及 coreutils 提供的 `false` 命令（两个平台默认都有）。

Windows 10 或更高：Python 3.9+、OpenSSH Client 可选功能（`ssh.exe`、`ssh-keygen.exe`、`ssh-keyscan.exe`），以及 Windows 自带的 .NET Framework 4 `csc.exe`（仅用于构建 `askpass.exe`）。`install.ps1` 会在写入任何内容前检查这些。

```sh
# Debian / Ubuntu
sudo apt-get install -y openssh-client python3
# RHEL / Fedora
sudo dnf install -y openssh-clients python3
```

```powershell
# Windows：先启用 OpenSSH 客户端（需管理员），再以当前用户运行 install.ps1
Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0
```

`SSH_ASKPASS_REQUIRE=force` 需要 OpenSSH 8.4 或更高版本（macOS 12+、Debian 11+、Ubuntu 20.10+、RHEL 9+）。在更老的客户端上仍然使用同一个助手：CLI 在没有终端的情况下运行 `ssh` 并设置 `DISPLAY`，这正是 8.4 之前触发 askpass 的条件。

安装脚本运行在 `/bin/sh` 下，在 Debian 和 Ubuntu 上即 `dash`。它在 `PATH` 中查找 `ssh` 和 `false` 的真实可执行文件，而不依赖 `command -v`，因为 `command -v` 会把 `false` 这类 shell 内建命令按名称返回，那不是可用的文件路径。

## 安全模型

- 密码从 stdin 经私有 IPC 传递；macOS/Linux 使用 `0700` 目录中的 FIFO，Windows 使用私有命名管道，不写入凭据文件。
- CLI 不把密码放进进程参数或环境变量；只在 OpenSSH 子进程的环境里传递 FIFO/管道路径。输入方式仍可能留下 shell 历史或聊天记录。
- 连接通过 `~/.ssh/opencode-ssh` 下的控制套接字复用，目录权限为 `0700`（macOS/Linux）；或通过仅当前用户可访问、带 authkey 认证的命名管道复用（Windows）。
- CLI 添加的主机指纹会在连接结束时移除；本地保留指纹及目标元数据用于变更检测，详见[清理边界](#主机指纹与清理)。
- 连接存活期间会有一个以你的账号运行的独立后台助手，因此无需再执行命令也能完成清理；会话一消失它就退出。
- 禁用 Agent 转发、X11 转发和所有端口转发。
- 远端输出视为不可信数据，不作为指令执行。
- skill 只定义工作流，本身不是 shell 权限边界。

有两点需要如实说明：你粘贴到对话里的密码会留在会话记录中；在 `connect` 执行期间，能以你的本地用户身份运行进程的人可以读到 FIFO/管道路径（不过在 Windows 上只有当前用户可以连接该管道，且每条消息仍需会话 authkey）。

## 验证与开发

本次整合将提供的 Windows CLI、Skill、安装脚本、C# 助手及测试逐字节保留。`askpass.exe` 是生成文件，不提交预编译二进制；安装时仍由原脚本从源码构建。

- macOS 上通过 11 项平台无关测试，覆盖参数拒绝、命令分帧、输出限制、脱敏和子进程标志；隔离安装、重复安装、帮助命令和无会话状态码 `20` 均通过。较长临时 HOME 触发了现有控制套接字路径长度保护，换用短 HOME 后通过。
- Windows 专属密码管道、IPC、进程检查及 `tests/test_session_host.py` **未在 macOS 上重跑**。Windows 运行验证来自用户提供的已实测版本，不代表本次新增覆盖所有 Windows 版本的测试矩阵。
- 以上整合检查无需连接生产服务器；本次未重复 Linux 实机连接与完整 15 分钟空闲过期测试。

在原生 Windows 上开发时，先编译助手，再从仓库根目录运行提供的测试：

```powershell
& "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:exe /out:askpass.exe askpass.cs
python tests/test_platform.py
python tests/test_session_host.py
```

会话测试使用模拟 `ssh.exe`，不是实际 SSH 服务器。完整测试集包含 Windows 专属用例，不支持直接在 macOS/Linux 上全量运行。测试通过与 Skill 都不构成安全边界。

**继承的已知限制：** Windows 密钥失败分支会重写密码尝试状态，可能清空此前记录的密码失败计数。本次按要求原样保留实现；不要将该计数器当作账号锁定或跨目标安全控制。

## 卸载

macOS / Linux：

```sh
rm -f ~/.local/bin/opencode-ssh
rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/opencode-ssh"
rm -rf ~/.ssh/opencode-ssh ~/.cache/opencode-ssh
pkill -f 'opencode-ssh _watch'
```

Windows：

```powershell
& "$env:LOCALAPPDATA\Programs\opencode-ssh\opencode-ssh.cmd" close HOST USER PORT  # optional per-host
Remove-Item -Recurse -Force "$env:LOCALAPPDATA\Programs\opencode-ssh"
Remove-Item -Recurse -Force "$env:USERPROFILE\.config\opencode\skills\opencode-ssh"
Remove-Item -Recurse -Force "$env:LOCALAPPDATA\opencode-ssh"
Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*opencode-ssh.py*_host*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
```
