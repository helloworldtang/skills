#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""通用批量推理：任何 OpenAI 兼容端点（本地 MLX / vLLM / 云 API）。

输入 JSONL：{"id": "...", "messages": [{"role": "...", "content": "..."}]}
输出 JSONL：{"id","response","finish_reason","usage","elapsed"}

特性：断点续跑（按 id 跳过）、thinking 开关、代理、api key、
      失败落 <out>.failed.json。

用法：
  python3 predict.py --base http://127.0.0.1:8001/v1 --model my-model \
      --in prompts.jsonl --out preds.jsonl
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import threading
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

LOCK = threading.Lock()
FAILED: list[dict] = []


def post(url: str, payload: dict, timeout: int, retries: int,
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


def gen(args, messages: list[dict], rid: str) -> dict:
    t0 = time.time()
    payload = {"model": args.model, "messages": messages,
               "temperature": args.temperature, "max_tokens": args.max_tokens}
    if args.thinking == "off":
        payload["chat_template_kwargs"] = {"enable_thinking": False}
    if args.thinking_disabled:
        payload["thinking"] = {"type": "disabled"}
    try:
        body = post(args.base, payload, args.timeout, args.retries, args.proxy, args.api_key)
    except Exception as e:                           # noqa: BLE001
        return {"id": rid, "error": str(e)[:300], "elapsed": round(time.time() - t0, 2)}

    ch = body["choices"][0]
    msg = ch.get("message") or {}
    u = body.get("usage") or {}
    return {
        "id": rid,
        "response": msg.get("content") or "",
        "finish_reason": ch.get("finish_reason"),
        "usage": {k: u.get(k) for k in
                  ("prompt_tokens", "completion_tokens", "time_to_first_token",
                   "generation_tokens_per_second", "total_time")},
        "elapsed": round(time.time() - t0, 2),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", required=True, help="OpenAI 兼容 base，如 http://host:8001/v1")
    ap.add_argument("--model", required=True)
    ap.add_argument("--in", dest="inp", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--api-key", default=os.environ.get("OPENAI_API_KEY", ""))
    ap.add_argument("--proxy", default=os.environ.get("HTTPS_PROXY") or os.environ.get("HTTP_PROXY") or "")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--max-tokens", type=int, default=2048)
    ap.add_argument("--temperature", type=float, default=0.0)
    ap.add_argument("--thinking", choices=["off", "default"], default="off")
    ap.add_argument("--thinking-disabled", action="store_true", help="DeepSeek V4：thinking.type=disabled")
    ap.add_argument("--timeout", type=int, default=600)
    ap.add_argument("--retries", type=int, default=3)
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args()

    rows = [json.loads(l) for l in open(args.inp, encoding="utf-8") if l.strip()]
    if args.limit:
        rows = rows[:args.limit]
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)

    done = set()
    if out.exists():
        for line in out.open(encoding="utf-8"):
            try:
                done.add(json.loads(line)["id"])
            except Exception:                        # noqa: BLE001
                pass
    todo = [r for r in rows if r["id"] not in done]
    print(f"{args.model} | 共 {len(rows)}，已完成 {len(done)}，待跑 {len(todo)}", flush=True)

    t0, n = time.time(), 0
    with out.open("a", encoding="utf-8") as f, ThreadPoolExecutor(args.workers) as ex:
        for res in ex.map(lambda r: gen(args, r["messages"], r["id"]), todo):
            if "error" in res:
                FAILED.append(res)
            else:
                n += 1
            with LOCK:
                f.write(json.dumps(res, ensure_ascii=False) + "\n")
                f.flush()
    if FAILED:
        Path(str(out) + ".failed.json").write_text(
            json.dumps(FAILED, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"完成 {n}，失败 {len(FAILED)}，用时 {time.time() - t0:.0f}s -> {out}", flush=True)
    return 0 if (n or not todo) else 1


if __name__ == "__main__":
    sys.exit(main())
