#!/bin/sh
set -eu
umask 077

source_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
config_dir=${XDG_CONFIG_HOME:-"$HOME/.config"}/opencode
skill_dir=$config_dir/skills/opencode-ssh
bin_dir=$HOME/.local/bin

os=$(uname -s)
case "$os" in
    Darwin) ssh_bin=/usr/bin/ssh; false_bin=/usr/bin/false ;;
    Linux) ssh_bin=$(command -v ssh || true); false_bin=$(command -v false || true) ;;
    *) echo "不支持的操作系统：$os（需要 macOS 或 Linux）" >&2; exit 1 ;;
esac

if [ -z "$ssh_bin" ] || [ ! -x "$ssh_bin" ] || [ -z "$false_bin" ] || [ ! -x "$false_bin" ]; then
    echo '未找到 OpenSSH 客户端 ssh 及系统 false 命令。请先安装系统 OpenSSH 客户端。' >&2
    exit 1
fi

python_bin=
for candidate in python3 python; do
    if command -v "$candidate" >/dev/null 2>&1 &&
       "$candidate" -c 'import sys; sys.exit(sys.version_info < (3, 9))'; then
        python_bin=$(command -v "$candidate")
        break
    fi
done
if [ -z "$python_bin" ]; then
    echo '未找到 Python 3.9+。请先安装 Python 3。' >&2
    exit 1
fi

mkdir -p "$skill_dir" "$bin_dir"
install -m 0755 "$source_dir/opencode-ssh" "$bin_dir/opencode-ssh"
install -m 0644 "$source_dir/SKILL.md" "$skill_dir/SKILL.md"
"$python_bin" - "$bin_dir/opencode-ssh" "$ssh_bin" "$false_bin" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
text = text.replace('SSH = "/usr/bin/ssh"', f'SSH = {sys.argv[2]!r}')
text = text.replace('FALSE = "/usr/bin/false"', f'FALSE = {sys.argv[3]!r}')
path.write_text(text)
PY
printf 'CLI  %s\nSkill %s\n' "$bin_dir/opencode-ssh" "$skill_dir/SKILL.md"
