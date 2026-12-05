#!/usr/bin/env bash
# 通用二进制发版：SSH 直传 .new → 原子替换 → 重启 → 自检（失败自动回滚）
# 全部参数走环境变量，凭证不进脚本不进 git：
#   HOST=root@<地址>            必填，SSH 目标
#   LOCAL_BIN=./app             必填，本地构建产物
#   REMOTE_BIN=/opt/app/app     必填，服务器上二进制绝对路径
#   SERVICE=myapp               可选，systemd 服务名（有才重启）
#   HEALTH_URL=http://127.0.0.1:8080/health  可选，重启后在服务器本机 curl 自检
#   SSHPASS=<密码>              可选，配 sshpass -e；不设则用当前用户的 ssh key
# 凭证文件：同目录 .env.local（*.local 已 gitignore）存在则自动 source，命令行 export 可覆盖。
set -euo pipefail

ENV_FILE="$(dirname "$0")/.env.local"
[ -f "$ENV_FILE" ] && { set -a; . "$ENV_FILE"; set +a; }

: "${HOST:?请设置 HOST=root@地址（.env.local 或环境变量）}"
: "${LOCAL_BIN:?请设置 LOCAL_BIN=本地构建产物路径}"
: "${REMOTE_BIN:?请设置 REMOTE_BIN=服务器上二进制绝对路径}"
SERVICE="${SERVICE:-}"
HEALTH_URL="${HEALTH_URL:-}"

if [ -n "${SSHPASS:-}" ]; then
  export SSHPASS
  SSH="sshpass -e ssh -o StrictHostKeyChecking=no"
else
  SSH="ssh -o StrictHostKeyChecking=no"
fi

echo "▶ 可达性检查"
$SSH "$HOST" 'echo ok' >/dev/null || { echo "❌ SSH 不可达，检查 HOST/凭证"; exit 1; }

echo "▶ 备份旧二进制 → $REMOTE_BIN.bak"
$SSH "$HOST" "cp $REMOTE_BIN $REMOTE_BIN.bak"

echo "▶ 管道直传 .new + chmod +x + 防空校验"
# ⚠️ cat > .new 默认 0644 无执行位——mv 前必须 chmod +x，否则 systemd 203/EXEC（真实事故）
cat "$LOCAL_BIN" | $SSH "$HOST" "cat > $REMOTE_BIN.new && chmod +x $REMOTE_BIN.new && test -s $REMOTE_BIN.new || { echo '❌ .new 为空或无执行位，中止'; exit 1; }"

echo "▶ md5 闸门"
if command -v md5 >/dev/null 2>&1; then L=$(md5 -q "$LOCAL_BIN"); else L=$(md5sum "$LOCAL_BIN" | awk '{print $1}'); fi
R=$($SSH "$HOST" "md5sum $REMOTE_BIN.new | awk '{print \$1}'")
[ "$L" = "$R" ] || { echo "❌ md5 不一致 本地=$L 远端=$R，中止"; exit 1; }

echo "▶ 原子替换（运行中二进制不能原地覆写，ETXTBSY）"
$SSH "$HOST" "mv $REMOTE_BIN.new $REMOTE_BIN"

rollback() {
  echo "↩️ 回滚：$REMOTE_BIN.bak"
  $SSH "$HOST" "mv $REMOTE_BIN.bak $REMOTE_BIN && chmod +x $REMOTE_BIN"
  if [ -n "$SERVICE" ]; then
    # systemd 启动限流：连败 5 次后 "Start request repeated too quickly"，reset-failed 解除
    $SSH "$HOST" "systemctl reset-failed $SERVICE 2>/dev/null; systemctl restart $SERVICE" \
      || echo "⚠️ 回滚重启失败：多为 systemd 启动限流，等 10s 后手动 systemctl restart $SERVICE"
  fi
}

if [ -n "$SERVICE" ]; then
  echo "▶ 重启 $SERVICE"
  $SSH "$HOST" "systemctl reset-failed $SERVICE 2>/dev/null; systemctl restart $SERVICE && sleep 1" \
    || { echo "❌ restart 失败"; rollback; exit 1; }
  $SSH "$HOST" "systemctl is-active --quiet $SERVICE" || { echo "❌ 服务未起来"; rollback; exit 1; }
fi

if [ -n "$HEALTH_URL" ]; then
  echo "▶ 自检 $HEALTH_URL"
  $SSH "$HOST" "curl -sf --max-time 10 $HEALTH_URL" >/dev/null || { echo "❌ 自检失败"; rollback; exit 1; }
fi

echo "✅ 发版完成（回滚位：$REMOTE_BIN.bak；验收通过前不删）"
