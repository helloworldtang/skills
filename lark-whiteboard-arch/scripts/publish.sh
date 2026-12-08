#!/usr/bin/env bash
# 把 DSL(JSON) / mermaid(.mmd) 写入一块已存在的飞书画板。
#
# 用法：
#   bash publish.sh <board_token> <diagram.json|diagram.mmd> [--append] [--idem <token>]
#
# 默认行为 = 覆盖重写（--overwrite）。追加用 --append。
#
# 为什么中间要过一道 whiteboard-cli：
#   画板只吃 OpenAPI 节点 JSON，不吃 DSL/mermaid；whiteboard-cli 负责这层转换。
set -euo pipefail

CLI_VER="${WHITEBOARD_CLI_VER:-^0.2.13}"

TOKEN="${1:?用法: publish.sh <board_token> <input.json|input.mmd> [--append]}"
IN="${2:?缺少输入文件}"
shift 2 || true

MODE="overwrite"
IDEM=""
while [ $# -gt 0 ]; do
  case "$1" in
    --append) MODE="append"; shift ;;
    --idem)   IDEM="${2:?--idem 需要一个值}"; shift 2 ;;
    *) echo "未知参数: $1" >&2; exit 1 ;;
  esac
done

[ -f "$IN" ] || { echo "找不到输入文件: $IN" >&2; exit 1; }
case "$TOKEN" in
  wbcn*|*[0-9a-zA-Z]) ;;
  *) echo "board token 长得不对: $TOKEN" >&2; exit 1 ;;
esac

# 幂等 token 由内容 hash 派生：同一次逻辑写入重试时必须复用同一个值，否则会写两遍。
if [ -z "$IDEM" ]; then
  HASH="$(shasum -a 256 "$IN" | cut -c1-12)"
  IDEM="wb-${HASH}"
fi

ARGS=(--whiteboard-token "$TOKEN" --source - --input_format raw --idempotent-token "$IDEM" --as user)
[ "$MODE" = "overwrite" ] && ARGS+=(--overwrite)

echo "▶ $IN → board $TOKEN ($MODE, idem=$IDEM)"

npx -y "@larksuite/whiteboard-cli@${CLI_VER}" -i "$IN" --to openapi --format json 2>/dev/null \
  | lark-cli whiteboard +update "${ARGS[@]}" 2>&1 \
  | python3 -c '
import json,sys
raw=sys.stdin.read()
try:
    r=json.loads(raw[raw.index("{"):])
except Exception:
    print(raw[-1500:]); raise SystemExit(1)
ok = r.get("ok")
print(("✓ 写入成功 " if ok else "✗ 写入失败 ") + str(r.get("data", {}).get("created_node_ids", r.get("error","")))[:160])
raise SystemExit(0 if ok else 1)
'

echo "▶ 核对：lark-cli whiteboard +export --whiteboard-token $TOKEN --output-type preview --output ./check.jpg --as user"
