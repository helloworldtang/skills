#!/usr/bin/env bash
# 看训练进度：会话、进程、内存、最新日志。只读。
set -euo pipefail
source "$(dirname "$0")/lib.sh"

ms_ssh "export ROOT=$MACSTUDIO_ROOT; bash -s" <<'REMOTE'
set -u
echo "== tmux 会话 =="
tmux ls 2>/dev/null || echo "无会话"
echo "== pidfile =="
eval "P=$ROOT"; ls -1 "$P"/logs/*.pid 2>/dev/null | while read -r f; do echo "$(basename "$f"): $(cat "$f")"; done || echo "无"
echo "== 训练进程 =="
ps -Ao pid,etime,%cpu,rss,command | grep -E 'mlx_lm[.]lora' | grep -v grep | head -5 || echo "无"
echo "== 系统内存 =="
vm_stat | head -4
echo "== 最新日志（末 15 行）=="
eval "L=$ROOT"
LOG="$(ls -t "$L"/logs/*.log 2>/dev/null | head -1 || true)"
if [[ -n "${LOG:-}" ]]; then
  echo "(file: $LOG)"
  tail -n 15 "$LOG"
else
  echo "无日志"
fi
REMOTE
