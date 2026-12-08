#!/usr/bin/env bash
# 一次性：把 IP/账号写进 ~/.ssh/config 的 Host macstudio，并收主机指纹。
# 用法: setup-host.sh <ip> <user> [port]
set -euo pipefail
source "$(dirname "$0")/lib.sh"

IP="${1:?usage: setup-host.sh <ip> <user> [port]}"
USER_NAME="${2:?usage: setup-host.sh <ip> <user> [port]}"
PORT="${3:-22}"
ALIAS="${MACSTUDIO_HOST}"
CFG="$HOME/.ssh/config"

mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
touch "$CFG"; chmod 600 "$CFG"

if grep -qE "^Host[[:space:]]+${ALIAS}$" "$CFG"; then
  ms_note "Host ${ALIAS} 已存在，跳过写入（如需改 IP 请先手动删除该段）"
else
  cp "$CFG" "$CFG.bak-$(date +%s)"
  cat >> "$CFG" <<EOF

Host ${ALIAS}
    HostName ${IP}
    User ${USER_NAME}
    Port ${PORT}
    IdentityFile ~/.ssh/id_ed25519
    IdentitiesOnly yes
    ServerAliveInterval 15
    ServerAliveCountMax 4
    StrictHostKeyChecking accept-new
    ControlMaster auto
    ControlPath ~/.ssh/cm-%r@%h:%p
    ControlPersist 8h
EOF
  ms_note "已写入 Host ${ALIAS}（备份 $CFG.bak-*）"
fi

ms_note "收主机指纹"
ssh-keyscan -p "$PORT" -t ed25519 "$IP" >> "$HOME/.ssh/known_hosts" 2>/dev/null || true

ms_note "验证连通（BatchMode，不会提示输密码）"
if ssh "${SSH_OPTS[@]}" "$ALIAS" 'echo OK' 2>/tmp/ms-setup.err; then
  ms_note "连通成功：$(ssh "${SSH_OPTS[@]}" "$ALIAS" 'hostname; whoami' | tr '\n' ' ')"
else
  echo "--- 失败原因 ---" >&2
  cat /tmp/ms-setup.err >&2
  cat >&2 <<'HINT'
常见原因：
  1) 公钥没装：在目标机执行
     mkdir -p ~/.ssh && chmod 700 ~/.ssh
     cat >> ~/.ssh/authorized_keys   # 粘贴本机 ~/.ssh/id_ed25519.pub，然后 chmod 600
  2) 目标机没开远程登录：sudo systemsetup -setremotelogin on
  3) IP/用户/端口不对，或不在同一网段
HINT
  exit 1
fi
