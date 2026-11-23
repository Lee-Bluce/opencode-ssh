#!/bin/sh
set -eu
umask 077

source_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
config_dir=${XDG_CONFIG_HOME:-"$HOME/.config"}/opencode
skill_dir=$config_dir/skills/opencode-ssh
bin_dir=$HOME/.local/bin

# Print the absolute path of an external executable found on PATH.
# `command -v` is deliberately not used: on Debian dash it reports shell
# builtins by name (e.g. "false"), which is not a file path and would fail
# an `[ -x ... ]` test even when /usr/bin/false exists.
find_executable() {
    name=$1
    remaining=${PATH:-/usr/bin:/bin}
    while :; do
        case "$remaining" in
            *:*)
                directory=${remaining%%:*}
                remaining=${remaining#*:}
                last=
                ;;
            *)
                directory=$remaining
                remaining=
                last=1
                ;;
        esac
        if [ -n "$directory" ]; then
            case "$directory" in
                /*) candidate=$directory/$name ;;
                *) candidate=$PWD/$directory/$name ;;
            esac
            if [ -f "$candidate" ] && [ -x "$candidate" ]; then
                printf '%s\n' "$candidate"
                return 0
            fi
        fi
        if [ -n "${last:-}" ]; then
            return 1
        fi
    done
}

os=$(uname -s)
case "$os" in
    Darwin|Linux) ;;
    *) echo "不支持的操作系统：$os（需要 macOS 或 Linux）" >&2; exit 1 ;;
esac

ssh_bin=$(find_executable ssh || true)
false_bin=$(find_executable false || true)
keygen_bin=$(find_executable ssh-keygen || true)
keyscan_bin=$(find_executable ssh-keyscan || true)
ps_bin=$(find_executable ps || true)

if [ -z "$ssh_bin" ]; then
    echo '未找到可执行的 OpenSSH 客户端 ssh。请安装 OpenSSH 客户端（Debian/Ubuntu：apt-get install -y openssh-client），并确认 ssh 位于 PATH 中。' >&2
    exit 1
fi
if [ -z "$false_bin" ]; then
    echo '未找到可执行的 false 命令。请检查 PATH，或安装 coreutils（提供 /usr/bin/false）。' >&2
    exit 1
fi
if [ -z "$keygen_bin" ] || [ -z "$keyscan_bin" ]; then
    echo '未找到 ssh-keygen 或 ssh-keyscan。它们随 OpenSSH 客户端一起安装，请检查 PATH。' >&2
    exit 1
fi
if [ -z "$ps_bin" ]; then
    echo '未找到 ps 命令。它是 POSIX 基础工具，请检查 PATH。' >&2
    exit 1
fi

python_bin=
for candidate in python3 python; do
    resolved=$(find_executable "$candidate" || true)
    if [ -n "$resolved" ] &&
       "$resolved" -c 'import sys; sys.exit(sys.version_info < (3, 9))' 2>/dev/null; then
        python_bin=$resolved
        break
    fi
done
if [ -z "$python_bin" ]; then
    echo '未找到 Python 3.9+。请先安装 Python 3.9 或更高版本，并确认 python3 位于 PATH 中。' >&2
    exit 1
fi

mkdir -p "$skill_dir" "$bin_dir"
install -m 0755 "$source_dir/opencode-ssh" "$bin_dir/opencode-ssh"
install -m 0644 "$source_dir/SKILL.md" "$skill_dir/SKILL.md"
"$python_bin" - "$bin_dir/opencode-ssh" "$ssh_bin" "$false_bin" "$keygen_bin" "$keyscan_bin" "$ps_bin" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
pairs = (
    ('SSH = "/usr/bin/ssh"', f"SSH = {sys.argv[2]!r}"),
    ('FALSE = "/usr/bin/false"', f"FALSE = {sys.argv[3]!r}"),
    ('SSH_KEYGEN = "/usr/bin/ssh-keygen"', f"SSH_KEYGEN = {sys.argv[4]!r}"),
    ('SSH_KEYSCAN = "/usr/bin/ssh-keyscan"', f"SSH_KEYSCAN = {sys.argv[5]!r}"),
    ('PS = "/bin/ps"', f"PS = {sys.argv[6]!r}"),
)
for current, replacement in pairs:
    if current not in text:
        raise SystemExit(f"无法在 {path} 中定位 {current}")
    text = text.replace(current, replacement)
path.write_text(text)
PY
printf 'CLI  %s\nSkill %s\n' "$bin_dir/opencode-ssh" "$skill_dir/SKILL.md"
