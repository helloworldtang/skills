#!/usr/bin/env bash
# 起一个 MLX LoRA 训练任务（tmux + caffeinate + 单任务锁）。
# 用法:
#   train.sh --name 9b-lora-v1 --model ~/models/qwen3.5-9b-4bit \
#            --data ~/work/<项目>/runs/v1/data --iters 600 [--batch 2] [--layers 16] \
#            [--lr 1e-5] [--seq 4096] [--resume adapters/xxx/adapters.safetensors] [-- 额外参数]
#   train.sh ... --print     # 只打印将要在远端执行的脚本，不启动
set -euo pipefail
source "$(dirname "$0")/lib.sh"

NAME=""; MODEL=""; DATA=""; ITERS=""
BATCH=2; LAYERS=16; LR=1e-5; SEQ=4096; RESUME=""; PRINT=0; EXTRA=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --name)   NAME="$2"; shift 2 ;;
    --model)  MODEL="$2"; shift 2 ;;
    --data)   DATA="$2"; shift 2 ;;
    --iters)  ITERS="$2"; shift 2 ;;
    --batch)  BATCH="$2"; shift 2 ;;
    --layers) LAYERS="$2"; shift 2 ;;
    --lr)     LR="$2"; shift 2 ;;
    --seq)    SEQ="$2"; shift 2 ;;
    --resume) RESUME="$2"; shift 2 ;;
    --print)  PRINT=1; shift ;;
    --)       shift; EXTRA=("$@"); break ;;
    *) ms_die "未知参数: $1" ;;
  esac
done

[[ -n "$NAME" && -n "$MODEL" && -n "$DATA" && -n "$ITERS" ]] \
  || ms_die "需要 --name --model --data --iters（详见脚本头部注释）"

# 让远端的 ~ 展开成远端 $HOME（本机与远端用户名可能不同）
rq() {
  case "$1" in
    "~/"*) printf '"$HOME/%s"' "${1#\~/}" ;;
    "~")   printf '"$HOME"' ;;
    *)     printf "'%s'" "$1" ;;
  esac
}

RUNNER="$(mktemp)"
trap 'rm -f "$RUNNER"' EXIT
cat > "$RUNNER" <<EOF
#!/usr/bin/env bash
set -uo pipefail
cd $MACSTUDIO_ROOT || exit 1
exec caffeinate -dimsu $(rq "$MACSTUDIO_PYTHON") -m mlx_lm.lora \\
  --model $(rq "$MODEL") \\
  --train \\
  --data $(rq "$DATA") \\
  --iters $ITERS \\
  --batch-size $BATCH \\
  --num-layers $LAYERS \\
  --learning-rate $LR \\
  --max-seq-length $SEQ \\
  --grad-checkpoint \\
  --adapter-path 'adapters/$NAME' \\
  ${RESUME:+--resume-adapter-file '$RESUME' }${EXTRA[*]:-} \\
  >> 'logs/$NAME.log' 2>&1
EOF

if [[ $PRINT == 1 ]]; then
  echo "--- 远端将执行 ---"; cat "$RUNNER"; exit 0
fi

ms_note "检查远端模型与数据是否存在"
ms_ssh "cd $MACSTUDIO_ROOT && test -e $(rq "$MODEL") && test -e $(rq "$DATA")" \
  || ms_die "远端找不到模型或数据：${MODEL} / ${DATA}（先 push-data.sh，或确认路径）"

# 单任务锁：只要有 mlx_lm.lora 进程就拒绝（不依赖 tmux）
RUNNING="$(ms_ssh "pgrep -fl 'mlx_lm[.]lora' 2>/dev/null || true")"
[[ -z "$RUNNING" ]] || ms_die "已有训练在跑：${RUNNING//$'\n'/ | }。Mac 无资源隔离，一次只允许一个任务。"

ms_note "准备远端目录"
ms_ssh "export R=$MACSTUDIO_ROOT; mkdir -p \"\$R/logs\" \"\$R/adapters\""

ms_note "上传启动脚本"
ms_scp "$RUNNER" "$MACSTUDIO_HOST:$MACSTUDIO_ROOT/logs/.run-$NAME.sh"

if ms_has_tmux; then
  ms_note "启动 tmux 会话 train-$NAME"
  ms_ssh "tmux new-session -d -s 'train-$NAME' 'bash $MACSTUDIO_ROOT/logs/.run-$NAME.sh'"
else
  ms_note "远端没有 tmux，退化用 nohup + pidfile"
  ms_ssh "export R=$MACSTUDIO_ROOT; cd \"\$R\" && nohup bash logs/.run-$NAME.sh >/dev/null 2>&1 & echo \$! > \"\$R/logs/$NAME.pid\""
fi

sleep 3
ms_note "前 5 行日志"
ms_ssh "export R=$MACSTUDIO_ROOT; tail -n 5 \"\$R/logs/$NAME.log\" 2>/dev/null || echo '（日志还没生成，可能启动失败）'"

cat <<TIP

下一步:
  scripts/status.sh                      # 看进度
  scripts/pull.sh runs/$NAME ./$NAME     # 训完拉产物
  ssh -L 8002:127.0.0.1:8002 \$MACSTUDIO_HOST   # 需要时开隧道
TIP
