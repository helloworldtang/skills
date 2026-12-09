#!/usr/bin/env bash
# 推理端点：只绑 127.0.0.1，外部走 ssh -L。用法: serve.sh start|stop|status [model]
set -euo pipefail
source "$(dirname "$0")/lib.sh"

PORT="${MACSTUDIO_SERVE_PORT:-8002}"
ACTION="${1:?usage: serve.sh start|stop|status [model-path]}"
MODEL="${2:-}"

case "$ACTION" in
  start)
    [[ -n "$MODEL" ]] || ms_die "start 需要模型路径"
    ms_ssh "tmux has-session -t serve 2>/dev/null" && ms_die "serve 会话已存在，先 serve.sh stop"

    # 远端启动脚本先 scp 再执行（与 train.sh 同款，避免多层引号把 ~ 和空格吃掉）
    RUNNER="$(mktemp)"
    trap 'rm -f "$RUNNER"' EXIT
    cat > "$RUNNER" <<EOF
#!/usr/bin/env bash
set -uo pipefail
cd $MACSTUDIO_ROOT || exit 1
exec $(rq "$MACSTUDIO_PYTHON") -m mlx_lm.server \\
  --model $(rq "$MODEL") \\
  --host 127.0.0.1 \\
  --port $PORT \\
  >> 'logs/serve.log' 2>&1
EOF
    ms_ssh "export R=$MACSTUDIO_ROOT; mkdir -p \"\$R/logs\""
    ms_scp "$RUNNER" "$MACSTUDIO_HOST:$MACSTUDIO_ROOT/logs/.run-serve.sh"

    if ms_has_tmux; then
      ms_ssh "tmux new-session -d -s serve 'bash $MACSTUDIO_ROOT/logs/.run-serve.sh'"
    else
      ms_ssh "export R=$MACSTUDIO_ROOT; cd \"\$R\" && nohup bash logs/.run-serve.sh >/dev/null 2>&1 & echo \$! > \"\$R/logs/serve.pid\""
    fi
    sleep 5
    ms_note "检查端点"
    ms_ssh "curl -s -m 5 http://127.0.0.1:$PORT/v1/models | head -c 300; echo"
    cat <<EOF

只在本机 127.0.0.1 监听。外部访问：
  ssh -N -L $PORT:127.0.0.1:$PORT \$$MACSTUDIO_HOST
EOF
    ;;
  stop)
    ms_ssh "tmux kill-session -t serve 2>/dev/null" || true
    ms_ssh "export R=$MACSTUDIO_ROOT; test -f \"\$R/logs/serve.pid\" && kill \$(cat \"\$R/logs/serve.pid\") 2>/dev/null; rm -f \"\$R/logs/serve.pid\"" || true
    ms_note "已停止"
    ;;
  status)
    ms_ssh "tmux ls 2>/dev/null | grep serve || echo '未运行'; curl -s -m 5 http://127.0.0.1:$PORT/v1/models | head -c 300; echo"
    ;;
  *)
    ms_die "未知动作 ${ACTION}（start|stop|status）"
    ;;
esac
