#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把金标装配成两种考法的模型输入（同一批题，唯一变量是材料）。

输入 gold JSONL：{"id","question","gold_answer","evidence":[...],
                  "answerable":bool,"category"}
输出：
  <out>/l1.jsonl  有资料：真证据 + N 条同领域干扰，打乱编号
  <out>/l2.jsonl  无资料：只给问题

用法：
  python3 build_inputs.py --gold gold.jsonl --out inputs --distractors 2
"""
from __future__ import annotations

import argparse
import json
import random
from pathlib import Path

SYS = "你是{domain}工程师。回答先给结论，再分点展开。资料不足时明确说明缺少什么，不要编造。"
MARK = "请依据上述资料回答问题："


def load(p: str) -> list[dict]:
    return [json.loads(l) for l in open(p, encoding="utf-8") if l.strip()]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--gold", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--distractors", type=int, default=2)
    ap.add_argument("--domain", default="领域")
    ap.add_argument("--seed", type=int, default=20260101)
    args = ap.parse_args()

    rows = load(args.gold)
    pool: dict[str, list[str]] = {}
    for r in rows:
        for e in r.get("evidence") or []:
            pool.setdefault(r.get("category", "-"), []).append(e)

    rng = random.Random(args.seed)
    outdir = Path(args.out)
    outdir.mkdir(parents=True, exist_ok=True)
    l1, l2 = [], []
    for r in rows:
        q = r["question"]
        ev = [e for e in (r.get("evidence") or []) if e.strip()]
        if r.get("answerable", True) is False or not ev:
            base, n_true = [], 0
        else:
            base, n_true = ev, len(ev)
        cand = [e for e in pool.get(r.get("category", "-"), []) if e not in base]
        if len(cand) < args.distractors:
            cand = [e for cat in pool.values() for e in cat if e not in base]
        dis = rng.sample(cand, min(args.distractors, len(cand)))
        chunks = base + dis
        rng.shuffle(chunks)
        ctx = "\n\n".join(f"[片段{i+1}] {c}" for i, c in enumerate(chunks))
        l1.append({"id": r["id"], "messages": [
            {"role": "system", "content": SYS.format(domain=args.domain)},
            {"role": "user", "content": f"{ctx}\n\n{MARK}{q}"}],
            "true_chunks": [i + 1 for i, c in enumerate(chunks) if c in base] if n_true else [],
            "n_true": n_true})
        l2.append({"id": r["id"], "messages": [{"role": "user", "content": q}]})

    for name, items in (("l1", l1), ("l2", l2)):
        p = outdir / f"{name}.jsonl"
        with p.open("w", encoding="utf-8") as f:
            for x in items:
                f.write(json.dumps(x, ensure_ascii=False) + "\n")
        print(f"{name}: {len(items)} -> {p}")


if __name__ == "__main__":
    main()
