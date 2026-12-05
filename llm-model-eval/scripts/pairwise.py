#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""成对比较复核：同一题两份回答，让裁判选更好的（双向，测位置偏差）。

输入：
  --pred-dir  目录，文件命名 <model>__<suite>.jsonl，内容 {"id","response"}
  --gold      JSONL: {"id","question","gold_answer"}
输出：
  --out-dir/<a>__<b>.jsonl，字段 {"id","flip","winner"}

只用于验证排序，不用来出分。双向一致率低说明成对比较本身噪声大。

用法：
  python3 pairwise.py --pred-dir preds --suite l1 --gold gold.jsonl \
      --models m1 m2 m3 --base https://api.deepseek.com/v1 --model deepseek-flash \
      --api-key $KEY --thinking-disabled
"""
from __future__ import annotations

import argparse
import itertools
import json
import os
import re
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

PROMPT = """你是资深评审。同一道题有两个回答 A 和 B，请只依据「参考答案」判断哪个更好：
- 结论更接近参考答案、关键点更全、数值/条件更准确的更好；
- 写得长、排版漂亮不算更好；
- 难分高下就选 tie。
只输出 JSON：{{"winner": "A" 或 "B" 或 "tie"}}

问题：{q}

参考答案：{g}

回答 A：
{a}

回答 B：
{b}
"""


def load(p: str) -> dict[str, dict]:
    return {json.loads(l)["id"]: json.loads(l) for l in open(p, encoding="utf-8") if l.strip()}


def post(url: str, payload: dict, timeout: int = 300, retries: int = 3,
         proxy: str = "", api_key: str = "") -> dict:
    data = json.dumps(payload).encode()
    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"
    h = {"http": proxy, "https": proxy} if proxy else {}
    opener = urllib.request.build_opener(urllib.request.ProxyHandler(h))
    last = None
    for i in range(retries):
        try:
            req = urllib.request.Request(url.rstrip("/") + "/chat/completions",
                                         data=data, headers=headers)
            with opener.open(req, timeout=timeout) as r:
                return json.loads(r.read())
        except Exception as e:                       # noqa: BLE001
            last = e
        import time
        time.sleep(2 * (i + 1))
    raise RuntimeError(str(last))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pred-dir", required=True)
    ap.add_argument("--suite", required=True)
    ap.add_argument("--gold", required=True)
    ap.add_argument("--models", nargs="+", required=True)
    ap.add_argument("--out-dir", default="pairwise")
    ap.add_argument("--sample", type=int, default=80)
    ap.add_argument("--base", required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--api-key", default=os.environ.get("OPENAI_API_KEY", ""))
    ap.add_argument("--proxy", default=os.environ.get("HTTPS_PROXY") or os.environ.get("HTTP_PROXY") or "")
    ap.add_argument("--workers", type=int, default=8)
    ap.add_argument("--thinking-disabled", action="store_true")
    args = ap.parse_args()

    gold = load(args.gold)
    preds = {m: load(str(Path(args.pred_dir) / f"{m}__{args.suite}.jsonl")) for m in args.models}
    ids = list(gold)[:args.sample]
    outdir = Path(args.out_dir)
    outdir.mkdir(parents=True, exist_ok=True)

    def ask(a: str, b: str, i: str, flip: bool) -> dict:
        x, y = preds[a][i]["response"], preds[b][i]["response"]
        if flip:
            x, y = y, x
        g = gold[i]
        body = {"model": args.model, "temperature": 0, "max_tokens": 512,
                "messages": [{"role": "user", "content": PROMPT.format(
                    q=g.get("question", ""), g=g.get("gold_answer", ""), a=x[:3000], b=y[:3000])}]}
        if args.thinking_disabled:
            body["thinking"] = {"type": "disabled"}
        try:
            txt = post(args.base, body, proxy=args.proxy, api_key=args.api_key)[
                "choices"][0]["message"].get("content") or ""
            m = re.search(r'"winner"\s*:\s*"(A|B|tie)"', txt)
            w = m.group(1) if m else None
        except Exception:                            # noqa: BLE001
            w = None
        if w and flip:
            w = {"A": "B", "B": "A"}.get(w, w)
        return {"id": i, "flip": flip, "winner": w}

    for a, b in itertools.combinations(args.models, 2):
        out = outdir / f"{a}__{b}.jsonl"
        jobs = [(i, f) for i in ids for f in (False, True)]
        with ThreadPoolExecutor(args.workers) as ex:
            res = list(ex.map(lambda t: ask(a, b, t[0], t[1]), jobs))
        with out.open("w", encoding="utf-8") as f:
            for r in res:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")
        print(f"{a} vs {b}: {sum(1 for r in res if r['winner'])}/{len(res)} 有效 -> {out}")


if __name__ == "__main__":
    main()
