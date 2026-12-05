#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""单裁判打分：对照参考答案给回答打 1–5 分（分层抽样、固定种子、可复现）。

输入：
  --pred  JSONL: {"id","response"}
  --gold  JSONL: {"id","question","gold_answer","answerable"(可选),"category"(可选)}
输出：
  JSONL: {"id","score","raw"}

裁判必须与被测模型不同源；同源只能作偏差对照，不能进主表。

用法：
  python3 judge.py --base https://api.deepseek.com/v1 --model deepseek-flash \
      --api-key $KEY --thinking-disabled --no-ct-kwargs \
      --pred preds.jsonl --gold gold.jsonl --sample 80 --out judge.jsonl
"""
from __future__ import annotations

import argparse
import json
import os
import random
import re
import time
import urllib.request
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

DEFAULT_RUBRIC = """你是资深评审。请只依据给定的「参考答案」，给「待评回答」打 1-5 分（整数）：
5 = 结论与参考答案一致，关键点齐全，有量化或工程细节，可直接指导实践
4 = 结论基本一致，个别关键点遗漏或不够深
3 = 结论部分偏离，或关键条件/数值缺失，只能参考
2 = 结论与参考答案矛盾，或有实质性错误
1 = 答非所问、空洞，或该答却拒答

硬规则：核心结论与参考答案相反，最高 2 分；数值、单位、条件与参考答案冲突，也最高 2 分；
不要因为篇幅长、结构漂亮而加分。只输出 JSON：{{"score": <1-5>}}

问题：{q}

参考答案：{g}

待评回答：{a}
"""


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
            time.sleep(2 * (i + 1))
    raise RuntimeError(str(last))


def sample_rows(preds: list[dict], gold: dict, n: int, seed: int) -> list[dict]:
    buckets: dict[str, list[dict]] = defaultdict(list)
    for r in preds:
        g = gold.get(r["id"])
        if g and g.get("answerable", True) is not False:
            buckets[g.get("category", "-")].append(r)
    rng = random.Random(seed)
    total = sum(len(v) for v in buckets.values()) or 1
    out: list[dict] = []
    for cat, items in buckets.items():
        k = max(1, round(n * len(items) / total))
        out.extend(rng.sample(items, min(k, len(items))))
    rng.shuffle(out)
    return out[:n]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pred", required=True)
    ap.add_argument("--gold", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--base", required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--api-key", default=os.environ.get("OPENAI_API_KEY", ""))
    ap.add_argument("--proxy", default=os.environ.get("HTTPS_PROXY") or os.environ.get("HTTP_PROXY") or "")
    ap.add_argument("--rubric", default="", help="提示词文件，需含 {q} {g} {a} 占位符")
    ap.add_argument("--sample", type=int, default=80)
    ap.add_argument("--seed", type=int, default=20260101)
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--judge-max-tokens", type=int, default=512)
    ap.add_argument("--thinking-disabled", action="store_true")
    ap.add_argument("--no-ct-kwargs", action="store_true")
    args = ap.parse_args()

    rubric = Path(args.rubric).read_text(encoding="utf-8") if args.rubric else DEFAULT_RUBRIC
    gold = {r["id"]: r for r in load(args.gold)}
    preds = load(args.pred)
    picks = sample_rows(preds, gold, args.sample, args.seed)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)

    def one(r: dict) -> dict:
        g = gold[r["id"]]
        prompt = rubric.format(q=g.get("question", ""), g=g.get("gold_answer", ""),
                               a=(r.get("response") or "")[:5000])
        body = {"model": args.model, "temperature": 0,
                "max_tokens": args.judge_max_tokens,
                "messages": [{"role": "user", "content": prompt}]}
        if not args.no_ct_kwargs:
            body["chat_template_kwargs"] = {"enable_thinking": False}
        if args.thinking_disabled:
            body["thinking"] = {"type": "disabled"}
        try:
            resp = post(args.base, body, proxy=args.proxy, api_key=args.api_key)
            txt = resp["choices"][0]["message"].get("content") or ""
            m = re.search(r"[1-5]", txt)
            return {"id": r["id"], "score": int(m.group()) if m else None, "raw": txt[:60]}
        except Exception as e:                       # noqa: BLE001
            return {"id": r["id"], "score": None, "error": str(e)[:200]}

    t0 = time.time()
    with ThreadPoolExecutor(args.workers) as ex:
        res = list(ex.map(one, picks))
    with out.open("w", encoding="utf-8") as f:
        for x in res:
            f.write(json.dumps(x, ensure_ascii=False) + "\n")
    ok = [x["score"] for x in res if x["score"]]
    print(f"{args.model}: {len(ok)}/{len(res)} 有效, mean={sum(ok)/len(ok):.2f}"
          if ok else f"{args.model}: 全部失败", f"({time.time() - t0:.0f}s) -> {out}")


if __name__ == "__main__":
    main()
