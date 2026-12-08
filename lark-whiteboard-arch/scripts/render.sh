#!/usr/bin/env bash
# 本地渲染 DSL / mermaid 为 PNG，用于写入画板前自查（不是最终产物）。
#
# 用法：
#   bash render.sh diagram.json [out.png] [scale]
#   bash render.sh diagram.mmd  [out.png] [scale]
#
# 流程：先跑 `--check` 做几何体检（文字溢出/节点重叠），再出图。
# 说明：
#   - 路径只用相对路径；绝对路径会被拒（unsafe file path）
#   - scale 默认 2（贴 PPT 用）；逻辑尺寸不变，像素翻倍
set -euo pipefail

CLI_VER="${WHITEBOARD_CLI_VER:-^0.2.13}"
WB="npx -y @larksuite/whiteboard-cli@${CLI_VER}"

IN="${1:?用法: render.sh <diagram.json|diagram.mmd> [out.png] [scale]}"
OUT="${2:-${IN%.*}.png}"
SCALE="${3:-2}"

[ -f "$IN" ] || { echo "找不到输入文件: $IN" >&2; exit 1; }
case "$IN" in
  *.json|*.mmd) ;;
  *) echo "只接受 .json(DSL) 或 .mmd(mermaid)" >&2; exit 1 ;;
esac

echo "▶ 几何体检 $IN"
$WB -i "$IN" --check 2>&1 | python3 -c '
import json,sys
raw=sys.stdin.read()
try:
    r=json.loads(raw[raw.index("{"):])
except Exception:
    print(raw[-800:]); raise SystemExit(0)
c=r.get("data",{}).get("check",{}) or {}
s=c.get("summary",{}) or {}
print("  errors=%s warnings=%s  overflow=%s overlap=%s occlusion=%s" % (
    c.get("errors"), c.get("warnings"), s.get("textOverflow"), s.get("nodeOverlap"), s.get("textOcclusion")))
for i in (c.get("issues") or [])[:5]:
    print("  !", json.dumps(i, ensure_ascii=False)[:200])
' || true

echo "▶ 渲染 $IN → $OUT (scale=${SCALE}x)"
$WB -i "$IN" -o "$OUT" -s "$SCALE" 2>&1 | python3 -c '
import json,sys
raw=sys.stdin.read()
try:
    r=json.loads(raw[raw.index("{"):])
except Exception:
    print(raw[-1200:]); raise SystemExit(1)
if r.get("error"):
    print("✗ 渲染失败:", r["error"]); raise SystemExit(1)
m=r.get("data",{}).get("metadata",{})
print("✓ %s  %sx%s  nodes=%s connectors=%s" % (
    r.get("data",{}).get("outputPath",""), m.get("width"), m.get("height"),
    m.get("nodeCount"), m.get("connectorCount")))
'
echo "▶ 打开 $OUT 目视复核（文字/对齐/连线），通过后再 publish.sh"
