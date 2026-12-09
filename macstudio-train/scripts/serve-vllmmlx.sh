#!/usr/bin/env bash
# vllm-mlx 连续批处理推理服务（Apple Silicon 上批量生成的首选）
# 用法：serve-vllmmlx.sh <模型路径> [端口]
#   依赖：独立 venv 内 pip install vllm-mlx（需 mlx-lm [0.31.3,0.32)，Python≥3.10；
#         若训练 venv 的 mlx-lm 是 0.32+，务必分 venv，见 SKILL.md「环境陷阱」）
#   启动后约 1~2 分钟加载完成，curl http://127.0.0.1:$PORT/v1/models 验证
#   效果（M5 Ultra 实测，9B bf16）：单流 25 tok/s → 8 并发聚合 349 tok/s
set -euo pipefail
MODEL=${1:?用法: serve-vllmmlx.sh <模型路径> [端口]}
PORT=${2:-8002}
# 默认用 SKILL.md「安装」段约定的独立 venv（与训练 venv 分开，mlx-lm 版本窗口不同）；
# 环境变量 MACSTUDIO_VLLM_PYTHON 可覆盖。回落到系统 python3 时 vllm-mlx 多半起不来。
PY=${MACSTUDIO_VLLM_PYTHON:-$HOME/work/venv-vlm/bin/python}
if [[ ! -x "$PY" ]]; then
  echo "WARN: $PY 不存在，回落 python3（若 vllm-mlx 装在别的 venv，请设 MACSTUDIO_VLLM_PYTHON）" >&2
  PY=python3
fi
LOG_DIR=$(dirname "$MODEL")/../logs
mkdir -p "$LOG_DIR"
nohup "$PY" -m vllm_mlx.cli serve "$MODEL" \
  --port "$PORT" \
  --continuous-batching \
  --use-paged-cache \
  > "$LOG_DIR/vllmmlx_serve.log" 2>&1 &
disown
echo "vllm-mlx serve 已启动 → 127.0.0.1:$PORT（日志: $LOG_DIR/vllmmlx_serve.log）"
echo "验证: curl -s -m 5 http://127.0.0.1:$PORT/v1/models"
