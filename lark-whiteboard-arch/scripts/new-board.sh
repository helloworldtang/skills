#!/usr/bin/env bash
# 在飞书文档里插入一块空白画板，并打印它的 board token（供 publish.sh 使用）。
#
# 用法：
#   bash new-board.sh <文档URL或doc_id> [锚点 block_id]
#
#   - 省略锚点：插到文档末尾
#   - 给锚点：插到该 block 之后（block_id 从 docs +fetch --detail with-ids 取）
#
# 注意：block_replace 之后 block_id 会变，锚点要用最新的。
set -euo pipefail

DOC="${1:?用法: new-board.sh <文档URL或doc_id> [anchor_block_id]}"
ANCHOR="${2:-}"

if [ -n "$ANCHOR" ]; then
  CMD=(--command block_insert_after --block-id "$ANCHOR")
else
  CMD=(--command append)
fi

lark-cli docs +update --doc "$DOC" "${CMD[@]}" \
  --content '<whiteboard type="blank"></whiteboard>' --as user 2>&1 \
  | python3 -c '
import json,sys
raw=sys.stdin.read()
try:
    r=json.loads(raw[raw.index("{"):])
except Exception:
    print(raw[-1500:]); raise SystemExit(1)
if not r.get("ok"):
    print("✗ 插入失败:", json.dumps(r.get("error", r), ensure_ascii=False)[:400]); raise SystemExit(1)

found=[]
def walk(x):
    if isinstance(x, dict):
        if x.get("block_type")=="whiteboard" and x.get("block_token"):
            found.append((x.get("block_id"), x.get("block_token")))
        for v in x.values(): walk(v)
    elif isinstance(x, list):
        for v in x: walk(v)
walk(r)

if not found:
    print("⚠ 接口返回 ok 但没解析到 whiteboard token，请用 docs +fetch 手工确认：")
    print(json.dumps(r, ensure_ascii=False)[:600]); raise SystemExit(2)

for bid, tok in found:
    print(f"block_id={bid}\nboard_token={tok}")
'
