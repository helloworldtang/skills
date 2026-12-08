#!/usr/bin/env bash
# 同步训练数据（根白名单 + 片段黑名单 + *.jsonl sha256 对账）。
# 用法: push-data.sh <本地目录> <远端相对路径>
# 白名单根由 MACSTUDIO_DATA_ROOTS 决定（冒号分隔），见 config.example.env。
set -euo pipefail
source "$(dirname "$0")/lib.sh"

SRC="${1:?usage: push-data.sh <local-dir> <remote-rel-path>}"
DEST="${2:?usage: push-data.sh <local-dir> <remote-rel-path>}"

[[ -d "$SRC" ]] || ms_die "本地目录不存在: $SRC"
SRC_ABS="$(cd "$SRC" && pwd -P)"

# 闸 1：必须在允许的数据根之下
in_roots() {
  local p="$1" root
  local IFS=':'
  for root in $MACSTUDIO_DATA_ROOTS; do
    [[ -n "$root" ]] || continue
    root="${root%/}"
    [[ "$p" == "$root" || "$p" == "$root"/* ]] && return 0
  done
  return 1
}
in_roots "$SRC_ABS" || ms_die "拒绝推送：不在 MACSTUDIO_DATA_ROOTS 之下 → $SRC_ABS
当前允许根: ${MACSTUDIO_DATA_ROOTS}（在 ~/.config/macstudio/env 里配）"

# 闸 2：敏感片段
case "$SRC_ABS" in
  */raw/team*|*/raw/customer*|*/raw/private*|*/.git*|*/deliverables*)
    ms_die "拒绝推送：路径命中敏感片段 → $SRC_ABS" ;;
  */raw/*)
    [[ "$MACSTUDIO_ALLOW_RAW" == "1" ]] \
      || ms_die "拒绝推送：路径含 /raw/（默认禁止）。确需请设 MACSTUDIO_ALLOW_RAW=1 → $SRC_ABS" ;;
esac

ms_note "目标 $MACSTUDIO_HOST:$MACSTUDIO_ROOT/$DEST"
ms_ssh "export R=$MACSTUDIO_ROOT/$DEST; mkdir -p \"\$R\""

ms_note "同步（排除 .git / *.pdf / .DS_Store / deliverables）"
rsync -az --info=stats2 \
  --exclude '.git' --exclude '*.pdf' --exclude '.DS_Store' --exclude 'deliverables' \
  "$SRC_ABS/" "$MACSTUDIO_HOST:$MACSTUDIO_ROOT/$DEST/"

# 闸 3：对账
ms_note "对账 *.jsonl sha256"
LOCAL_MANIFEST="$(mktemp)"; REMOTE_MANIFEST="$(mktemp)"
trap 'rm -f "$LOCAL_MANIFEST" "$REMOTE_MANIFEST"' EXIT

( cd "$SRC_ABS" && find . -type f -name '*.jsonl' -print0 \
    | xargs -0 shasum -a 256 2>/dev/null | LC_ALL=C sort -k2 ) > "$LOCAL_MANIFEST" || true
ms_ssh "export R=$MACSTUDIO_ROOT/$DEST; cd \"\$R\" && find . -type f -name '*.jsonl' -print0 \
    | xargs -0 shasum -a 256 2>/dev/null | LC_ALL=C sort -k2" > "$REMOTE_MANIFEST" || true

if diff -q "$LOCAL_MANIFEST" "$REMOTE_MANIFEST" >/dev/null; then
  ms_note "一致（$(wc -l < "$LOCAL_MANIFEST" | tr -d ' ') 个 jsonl）"
else
  echo "--- 仅本地 ---" >&2; comm -23 "$LOCAL_MANIFEST" "$REMOTE_MANIFEST" | head -10 >&2
  echo "--- 仅远端 ---" >&2; comm -13 "$LOCAL_MANIFEST" "$REMOTE_MANIFEST" | head -10 >&2
  ms_die "sha256 不一致，已中止（检查 exclude 规则、传输中断或远端旧文件）"
fi

ms_note "完成: $MACSTUDIO_ROOT/$DEST"
