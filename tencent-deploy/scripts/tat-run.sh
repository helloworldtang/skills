#!/usr/bin/env bash
# 腾讯云 TAT（自动化助手）远程执行：本地脚本 → base64 → RunCommand → 轮询回读输出
# 用法: tat-run.sh <instance-id> <脚本文件> [timeout秒]
#   instance-id: 轻量 lhins-xxx / CVM ins-xxx，同一命令通用
#   profile:     环境变量 TAT_PROFILE（默认 default），凭证在 ~/.tccli/
#   region:      环境变量 TAT_REGION（默认随 profile 配置；实例查不到先核对 region——
#                profile 默认 region 不一定是机器所在 region，用 DescribeInstances --region 扫）
# 前置：实例须已装 tat_agent，否则报 ResourceUnavailable.AgentNotInstalled
set -euo pipefail
INST="${1:?用法: tat-run.sh <instance-id> <脚本文件> [timeout秒]}"
SCRIPT="${2:?缺脚本文件}"
TMO="${3:-60}"
PROFILE="${TAT_PROFILE:-default}"
REGION_ARG=""
[ -n "${TAT_REGION:-}" ] && REGION_ARG="--region $TAT_REGION"

# 坑1拦截：TAT 脚本在服务器执行，引用本地路径得空包——动态值必须先内联
if grep -nE '\$\(cat |\$\(\< |cat +(~/|\./|/Users/)' "$SCRIPT"; then
  echo "❌ 检测到疑似本地文件引用——服务器侧读到的是空。把动态值内联进脚本后重试。"
  exit 1
fi

B64=$(base64 -i "$SCRIPT" | tr -d '\n')
# 坑0：tccli 对 API 错误退出码非 0（实测 255），且错误文本走 stdout——set -e 下命令替换
# 会静默退出，必须 || true 接住再检查内容
RESP=$(tccli tat RunCommand --profile "$PROFILE" $REGION_ARG \
  --Content "$B64" --InstanceIds "[\"$INST\"]" --CommandType SHELL --Timeout "$TMO" \
  --output json 2>&1) || true
if echo "$RESP" | grep -q 'TencentCloudSDKException'; then
  echo "❌ RunCommand 失败："
  echo "$RESP" | grep -E 'code:|message:'
  echo "   提示：AgentNotInstalled=实例未装 tat_agent；AuthFailure=凭证/profile；InstanceIdInvalid=查对 region（DescribeInstances --region 扫）"
  exit 1
fi
INV=$(echo "$RESP" | python3 -c 'import sys,json;print(json.load(sys.stdin)["InvocationId"])')
echo "▶ InvocationId=${INV}，轮询回读..."

for _ in $(seq 1 45); do
  sleep 2
  ST=$(tccli tat DescribeInvocationTasks --profile "$PROFILE" $REGION_ARG \
    --Filters "[{\"Name\":\"invocation-id\",\"Values\":[\"$INV\"]}]" \
    --output json 2>&1) || true
  echo "$ST" | grep -q TencentCloudSDKException && { echo "❌ 回读失败：$ST"; exit 1; }
  DONE=$(echo "$ST" | python3 -c '
import sys,json
t=json.load(sys.stdin)["InvocationTaskSet"]
print("y" if t and t[0].get("TaskStatus") in ("SUCCESS","FAILED","TIMEOUT","BROKEN") else "n")')
  if [ "$DONE" = "y" ]; then
    echo "$ST" | python3 -c '
import sys,json,base64
t=json.load(sys.stdin)["InvocationTaskSet"][0]
print("State:", t.get("TaskStatus"))
r=t.get("TaskResult") or {}
o=r.get("Output","")
print("ExitCode:", r.get("ExitCode"))
print(base64.b64decode(o).decode(errors="replace") if o else "(内联输出为空——脚本内应把关键结果落盘，改走读回通道)")'
    exit 0
  fi
done
echo "❌ 轮询超时；手动查：tccli tat DescribeInvocationTasks --profile $PROFILE --Filters '{\"Name\":\"invocation-id\",\"Values\":[\"$INV\"]}'"
exit 1
