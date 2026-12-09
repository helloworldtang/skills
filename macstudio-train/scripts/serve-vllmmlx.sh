#!/usr/bin/env bash
# vllm-mlx 连续批处理推理服务（Apple Silicon 上批量生成的首选）
# 用法：scripts/serve-vllmmlx.sh <模型路径> [端口]
#   依赖：venv 内 pip install vllm-mlx（需 mlx-lm 0.31.3~0.32，Python≥3.10）
# 效果（M5 Ultra 实测，9B bf16）：单流 25 tok/s → 8 并发聚合 349 tok/s（14 倍）
set -euo pipefail
MODEL=${1:?用法: serve-vllmmlx.sh <模型路径> [端口]}
PORT=${2:-8002}
PY=${MACSTUDIO_VLLM_PYTHON:-python3}
nohup "$PY" -m vllm_mlx.cli serve "$MODEL" \
  --port "$PORT" \
  --continuous-batching \
  --use-paged-cache \
  > "$(dirname "$MODEL")/../logs/vllmmlx_serve.log" 2>&1 &
disown
echo "vllm-mlx serve 已启动 → 127.0.0.1:$PORT（日志: $(dirname "$MODEL")/../logs/vllmmlx_serve.log）"
