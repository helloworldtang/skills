#!/usr/bin/env bash
# macstudio-train 公共配置与 SSH 封装
# 真实主机信息只在 ~/.ssh/config 的 Host 别名与 ~/.config/macstudio/env 里，
# 本文件与技能目录都不含 IP / 账号 / 密码。

set -euo pipefail

CONFIG_FILE="${MACSTUDIO_CONFIG:-$HOME/.config/macstudio/env}"
if [[ -f "$CONFIG_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$CONFIG_FILE"
fi

MACSTUDIO_HOST="${MACSTUDIO_HOST:-macstudio}"
MACSTUDIO_ROOT="${MACSTUDIO_ROOT:-~/work}"
MACSTUDIO_DATA_ROOTS="${MACSTUDIO_DATA_ROOTS:-$HOME/datasets}"
MACSTUDIO_ALLOW_RAW="${MACSTUDIO_ALLOW_RAW:-0}"
MACSTUDIO_SERVE_PORT="${MACSTUDIO_SERVE_PORT:-8002}"
MACSTUDIO_PYTHON="${MACSTUDIO_PYTHON:-python3}"
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=15 -o ServerAliveCountMax=4)

ms_ssh() { ssh "${SSH_OPTS[@]}" "$MACSTUDIO_HOST" "$@"; }
ms_scp() { scp -q "${SSH_OPTS[@]}" "$@"; }
ms_die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
ms_note() { printf '== %s\n' "$*"; }

# 远端是否装了 tmux（没有就退化成 nohup + pidfile）
ms_has_tmux() { ms_ssh "command -v tmux >/dev/null 2>&1"; }

# 远端路径引用：让 `~/x` 展开成远端 $HOME（本机与远端用户名可能不同）。
# 返回带引号的字面量，须嵌入远端脚本/命令里执行，不能在本机 eval。
rq() {
  case "$1" in
    "~/"*) printf '"$HOME/%s"' "${1#\~/}" ;;
    "~")   printf '"$HOME"' ;;
    *)     printf "'%s'" "$1" ;;
  esac
}
