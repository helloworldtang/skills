#!/usr/bin/env bash
# 拉回产物（只拉产物类文件，不回传数据）。
# 用法: pull.sh <远端相对路径> <本地目录>
set -euo pipefail
source "$(dirname "$0")/lib.sh"

SRC_REL="${1:?usage: pull.sh <remote-rel-path> <local-dir>}"
DST="${2:?usage: pull.sh <remote-rel-path> <local-dir>}"
mkdir -p "$DST"

ms_note "拉取 $MACSTUDIO_HOST:$MACSTUDIO_ROOT/$SRC_REL → $DST"
rsync -az --prune-empty-dirs --info=stats2 \
  --include '*/' \
  --include '*.safetensors' --include '*.jsonl' --include '*.json' \
  --include '*.log' --include '*.md' --include '*.txt' \
  --exclude '*' \
  "$MACSTUDIO_HOST:$MACSTUDIO_ROOT/$SRC_REL/" "$DST/"

ms_note "完成"
du -sh "$DST" 2>/dev/null || true
