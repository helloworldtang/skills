#!/usr/bin/env bash
# 体检：机器、wired 上限、磁盘、依赖、当前任务。只读。
set -euo pipefail
source "$(dirname "$0")/lib.sh"

ms_ssh "export ROOT=$MACSTUDIO_ROOT MS_PY='$MACSTUDIO_PYTHON'; bash -s" <<'REMOTE'
set -u
echo "== 机器 =="
hostname; sw_vers -productVersion; uname -m
sysctl -n hw.model hw.memsize hw.ncpu 2>/dev/null | paste -sd' ' -
echo "== wired 上限（字节 / 是否被手工设置）=="
sysctl -n vm.global_user_wire_limit 2>/dev/null || echo "n/a"
echo "iogpu.wired_limit_mb = $(sysctl -n iogpu.wired_limit_mb 2>/dev/null)"
echo "== 磁盘 / =="
df -h / | tail -1
echo "== 工作目录 =="
eval "D=$ROOT"; ls -d "$D" 2>/dev/null || echo "MISSING ${D}（先 mkdir -p）"
echo "== 依赖 =="
for c in tmux python3 rsync; do command -v "$c" >/dev/null || echo "MISSING $c"; done
eval "PYEXE=$MS_PY"   # MACSTUDIO_PYTHON 支持 ~ 写法，在远端展开成训练实际用的解释器
"${PYEXE:-python3}" - <<'PY' 2>&1 | tail -2
try:
    import mlx.core as mx
    print("mlx device:", mx.default_device())
except Exception as e:
    print("mlx NOT usable:", type(e).__name__, e)
PY
echo "== 当前任务 =="
tmux ls 2>/dev/null || echo "no tmux session"
ps -Ao pid,etime,command | grep -E 'mlx_lm[.]lora|mlx_lm[.]server' | head -5 || true
echo "== 已占用的推理端口（与训练抢内存的头号嫌疑）=="
lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | grep -Ei 'python|oMLX|ollama|mlx' | head -5 || echo "无"
echo "== 最近日志 =="
eval "L=$ROOT"; ls -t "$L"/logs/*.log 2>/dev/null | head -3 || echo "no log yet"
REMOTE
