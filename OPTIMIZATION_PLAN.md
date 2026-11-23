# OpenCode SSH 安装兼容性优化任务书

## 任务目标

修复 `install.sh` 在 Debian `/bin/sh`（`dash`）环境中的系统命令探测问题，并审查安装流程的跨平台兼容性。按本任务书实施后，应能在 Debian `/bin/sh` 环境正确识别系统 `ssh` 和 `false` 可执行文件，且不得破坏 macOS 安装。

本任务只涉及安装脚本兼容性审查、修复与验证；不扩展 CLI 功能，不修改 SSH 连接策略、远端诊断命令或 skill 工作流，也不自动提交或推送 GitHub。

## 已知问题与根因

当前 `install.sh` Linux 分支大致如下：

```sh
Linux) ssh_bin=$(command -v ssh || true); false_bin=$(command -v false || true) ;;
```

`command -v` 可返回 shell 内建命令的名称，而不一定返回外部文件路径。在 Debian 的 `dash` 下，`command -v false` 可能输出 `false`。脚本随后执行：

```sh
[ ! -x "$false_bin" ]
```

这会检查名为 `false` 的相对路径，而不是 `/usr/bin/false`，因而即使 `/usr/bin/false` 和 `/usr/bin/ssh` 均存在，安装仍可能中止。后续脚本会把探测结果写入 CLI 的 `FALSE` 常量，因此探测结果必须是可执行文件路径，不能只是 shell 内建名称。

## 修改范围

### 必须修改

- `install.sh`：修复 Linux 外部命令路径探测，并检查安装流程的 POSIX shell 与 macOS/Linux 兼容性问题。
- `README.md`：仅在依赖或安装说明经审查确需调整时更新；保持文档与实际安装器行为一致。
- 可新增窄范围验证脚本或测试文件，前提是无需引入第三方依赖且维护成本合理。

### 不得修改

- `opencode-ssh` 的 SSH 参数、连接复用行为、命令白名单和远端检查行为。
- `SKILL.md` 的工作流和权限边界。
- GitHub 仓库可见性、远端地址、分支或发布配置。
- 用户的 SSH 配置、`known_hosts`、OpenCode 全局设置或其他本地 skill。
- 不得以捕获并忽略安装错误的方式绕过问题；不得使用 `sudo`。

## 实施要求

### 1. 修复可执行文件路径探测

1. 在 Linux 上保证 `ssh_bin`、`false_bin` 最终为真实、可执行文件路径。
2. 至少正确支持常见 Debian 路径 `/usr/bin/ssh` 与 `/usr/bin/false`，且不得把 shell 内建名（如 `false`）当成路径。
3. 探测应兼容 POSIX `/bin/sh`，不得依赖 Bash 专有语法、数组或外部第三方工具。
4. 若采用 PATH 搜索，应确保得到的是外部可执行文件路径；不能仅验证 `command -v` 返回值非空。实现可优先检查标准绝对路径，再使用经过验证的 PATH 查找方式，具体方案由执行者结合脚本结构确定。
5. 保留当前失败时的非零退出和可读错误提示；缺少依赖时提示应指出缺失的程序。
6. macOS 继续使用其现有有效路径或等价的可靠探测方式，不得因 Linux 修复而退化。
7. Python 生成 CLI 常量的逻辑必须接收并写入真实路径。安装后检查 `SSH` 与 `FALSE` 的值，确认均指向当前系统可执行文件。

### 2. 审查相邻安装兼容性

审查 `install.sh` 中与安装相关的命令和路径处理，至少覆盖：

- `/bin/sh` POSIX 语法及 Debian `dash` 执行行为。
- `dirname`、`install`、`mkdir`、`uname`、`command` 等系统命令的可用性、参数用法和错误处理。
- Python 3.9+ 探测：正确处理缺少 Python、版本过低及候选命令不可用的情况；不得因一个候选失败而错误阻止后续候选。
- 带空格的源码目录、`HOME`、`XDG_CONFIG_HOME` 路径及路径引用。
- 安装目录创建、权限设置、文件覆盖行为和失败时退出状态。
- 脚本自身的路径定位（从其他当前目录运行、脚本路径含空格）。
- macOS 与 Debian/Linux 的差异，尤其是 `install` 参数、常用工具路径和 Shell 行为。

审查结论要写入交付摘要：指出发现的问题、是否修复、未修复项及理由。不要为了理论上的可移植性做无关重构。若发现超出本任务边界的风险，记录为后续事项，不扩大修改范围。

### 3. 验证并交付证据

验证至少包含下列项目，并在最终报告中记录命令、退出码和关键结果：

#### A. 静态与 Shell 语法检查

```sh
sh -n install.sh
```

如果环境提供 ShellCheck，可额外运行：

```sh
shellcheck install.sh
```

ShellCheck 未安装时，不为此安装系统包；记录为未执行即可。

#### B. Debian `dash` 缺陷回归

在 Debian 环境用 `/bin/sh`（确认其指向或实际执行为 `dash`）运行安装器。要求：

- `/usr/bin/ssh` 与 `/usr/bin/false` 存在时，安装成功。
- 安装生成的 CLI 中 `SSH` 和 `FALSE` 是真实文件路径，分别可执行。
- 在探测阶段验证 `command -v false` 返回 `false` 的环境下，安装仍不把 `false` 当成路径。
- Python 3.9+ 存在，验证 `--help` 成功。

推荐使用一次性 Debian 容器或虚拟机，不要在生产服务器或用户实际目录中做破坏性测试。若无法运行容器，可使用临时目录和受控 PATH 构造回归测试，但必须明确标记为模拟测试，不得宣称完成了真实 Debian 验证。

#### C. 安装器成功路径与隔离

使用临时 HOME、临时 XDG_CONFIG_HOME 和项目副本运行安装器，确保测试不改动真实用户安装：

- CLI 安装到临时 `$HOME/.local/bin/opencode-ssh`。
- skill 安装到临时 `$XDG_CONFIG_HOME/opencode/skills/opencode-ssh/SKILL.md`。
- 安装出的 CLI 可执行且 `--help` 返回 0。
- `SSH` 与 `FALSE` 常量均为已验证的绝对路径。

测试结束清理仅限本次创建的临时目录。

#### D. 缺依赖和错误路径

至少验证一个关键依赖缺失时安装失败且返回非零，并输出具体、可操作的错误信息；建议分别验证缺失 `ssh` 和缺失 `false`。确保失败不会静默继续，也不会在验证依赖之前改写用户已有 CLI 或 skill 文件。

#### E. macOS 回归

在 macOS 上对修改后的安装器运行语法检查及隔离安装测试。要求保留当前支持行为，生成的 CLI `--help` 返回 0，且 `SSH`、`FALSE` 路径有效。若没有 macOS 环境，不得声称已验证；记录未验证项目及执行条件。

## 验收标准

- Debian `dash` 环境下，已安装 `/usr/bin/ssh` 和 `/usr/bin/false` 时不再因 `command -v false` 返回内建名而失败。
- CLI 配置的 `SSH`、`FALSE` 值均为真实可执行文件路径。
- 正常安装成功，缺少必要依赖时明确失败。
- macOS 现有安装行为无回归；若本轮没有 macOS 实机验证，清楚披露。
- `sh -n install.sh` 通过。
- 安装器没有修改 SSH 配置、`known_hosts`、全局 OpenCode 设置或其他 skill。
- 审查过的相邻兼容性风险及其处理结论有记录。
- 最终交付包含修改文件摘要、实际验证命令和结果、未验证项及剩余风险。
- 不创建 Git commit，不推送 GitHub，除非项目所有者另行明确要求。

## 执行建议

1. 阅读当前 `install.sh`、`opencode-ssh` 中 `SSH`/`FALSE` 常量使用方式及 README 安装要求。
2. 先建立临时 HOME/XDG 安装测试，捕获当前实现中的失败行为或构造针对性回归测试。
3. 最小化修改 Linux 路径探测，并同步修复审查确认的安装流程问题。
4. 运行本任务书列出的静态、Debian、缺依赖和 macOS 验证；不能运行的环境明确披露。
5. 检查最终 diff，确认改动严格落在任务范围，并按验收标准提交执行报告。
