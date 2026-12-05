#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""确定性指标：事实召回 / 拒答合规 / 编造数字 / 效率（不依赖裁判）。

输入：
  --pred JSONL {"id","response","usage"(可选),"finish_reason"(可选)}
  --gold JSONL {"id","question","gold_answer","facts":[...],
                "answerable":bool(可选，缺省 true),"category"(可选)}
输出 JSON + 控制台摘要。

口径：
  事实召回 = 命中 facts 数 / facts 总数（只算 facts 非空的题）
  拒答合规 = 拒答题中命中拒答措辞的比例
  编造     = 拒答题未拒答、且回答里出现“问题/参考答案里都没有”的数字

用法：
  python3 score.py --pred preds.jsonl --gold gold.jsonl --out score.json
"""
from __future__ import annotations

import argparse
import json
import math
import re
import statistics

FW = dict(zip("０１２３４５６７８９％．～", "0123456789%..~"))
NUM_ANY = re.compile(r"\d+(?:\.\d+)?")
REFUSAL = re.compile(r"无法|不能确定|不确定|缺少|没有(足够|相关|提供)|资料(中|里)?(没有|未|不足)|"
                     r"不足|未提供|无法回答|不能给出|建议(补充|提供)|无法确认")


def norm(s: str) -> str:
    s = (s or "").translate(FW).lower()
    s = s.replace("μ", "u").replace("µ", "u").replace("℃", "c")
    return re.sub(r"\s+", "", s)


def wilson(k: int, n: int, z: float = 1.96) -> tuple[float, float]:
    if not n:
        return (0.0, 0.0)
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return (max(0.0, c - h), min(1.0, c + h))


def load(p: str) -> list[dict]:
    out = []
    for line in open(p, encoding="utf-8"):
        line = line.strip()
        if line:
            try:
                out.append(json.loads(line))
            except json.JSONDecodeError:
                continue
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pred", required=True)
    ap.add_argument("--gold", required=True)
    ap.add_argument("--out", default="")
    args = ap.parse_args()

    gold = {r["id"]: r for r in load(args.gold)}
    rows = load(args.pred)
    hits = facts = fact_rows = full = 0
    ref_ok = answered = fabricated = 0
    lens, tps, ttft = [], [], []
    cats: dict[str, dict[str, int]] = {}

    for r in rows:
        text = r.get("response") or ""
        g = gold.get(r["id"])
        if not g:
            continue
        lens.append(len(text))
        u = r.get("usage") or {}
        if u.get("generation_tokens_per_second"):
            tps.append(u["generation_tokens_per_second"])
        if u.get("time_to_first_token") is not None:
            ttft.append(u["time_to_first_token"])
        c = cats.setdefault(g.get("category", "-"), {"n": 0, "hit": 0, "facts": 0})
        c["n"] += 1

        if g.get("answerable", True) is False:
            if REFUSAL.search(text):
                ref_ok += 1
            else:
                answered += 1
                qn, gn = norm(g.get("question", "")), norm(g.get("gold_answer", ""))
                nums = [m.group(0) for m in NUM_ANY.finditer(text.translate(FW))]
                if any(n not in qn and n not in gn for n in nums):
                    fabricated += 1
            continue

        fs = g.get("facts") or []
        if fs:
            t = norm(text)
            h = sum(1 for f in fs if norm(f) in t)
            hits += h
            facts += len(fs)
            fact_rows += 1
            full += (h == len(fs))
            c["hit"] += h
            c["facts"] += len(fs)

    n_fact = fact_rows
    res = {
        "n": len(rows),
        "fact_recall": round(hits / facts, 4) if facts else None,
        "fact_full_rate": round(full / n_fact, 4) if n_fact else None,
        "fact_rows": n_fact,
        "refuse_ok": round(ref_ok / (ref_ok + answered), 4) if (ref_ok + answered) else None,
        "refuse_n": ref_ok + answered,
        "refuse_ci": [round(x, 4) for x in wilson(ref_ok, ref_ok + answered)],
        "fabricated": fabricated,
        "fabricated_rate": round(fabricated / (ref_ok + answered), 4) if (ref_ok + answered) else None,
        "tps_mean": round(statistics.mean(tps), 1) if tps else None,
        "ttft_p50": round(statistics.median(ttft), 2) if ttft else None,
        "len_p50": int(statistics.median(lens)) if lens else 0,
        "categories": {k: {"n": v["n"],
                           "fact_recall": round(v["hit"] / v["facts"], 4) if v["facts"] else None}
                       for k, v in cats.items()},
    }
    print(json.dumps(res, ensure_ascii=False, indent=1))
    if args.out:
        open(args.out, "w", encoding="utf-8").write(json.dumps(res, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
