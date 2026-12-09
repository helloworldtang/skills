#!/usr/bin/env python3
"""批量评测生成驱动：把 jsonl 评测集通过 vllm-mlx 服务并行生成答案。

用法（在 Mac 本机）：
  python3 gen-batch-driver.py --url http://127.0.0.1:8002/v1/chat/completions \
    --model <模型路径或id> --input <eval_in.jsonl> --out <answers.jsonl> \
    [--concurrency 12] [--max-tokens 3072] [--start 0] [--end 0]

特性：
  - 断点续跑：输出文件里已有有效答案（>5 字）的 idx 自动跳过
  - 聚合吞吐每 20 条打印一次
  - 错误行落盘（带 error 字段），不影响续跑
数据格式：{"messages":[{"role":"system",...},{"role":"user",...}]}
"""
import argparse, json, time
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

ap = argparse.ArgumentParser()
ap.add_argument("--url", required=True)
ap.add_argument("--model", required=True)
ap.add_argument("--input", required=True)
ap.add_argument("--out", required=True)
ap.add_argument("--concurrency", type=int, default=12)
ap.add_argument("--max-tokens", type=int, default=3072)
ap.add_argument("--start", type=int, default=0)
ap.add_argument("--end", type=int, default=0)
a = ap.parse_args()

rows = [json.loads(l) for l in open(a.input, encoding="utf-8") if l.strip()]
end = a.end or len(rows)
seg = rows[a.start:end]
out = Path(a.out)

done = set()
if out.exists():
    for l in out.open(encoding="utf-8"):
        try:
            d = json.loads(l)
            if len(d.get("answer", "")) > 5:
                done.add(d["idx"])
        except Exception:
            pass
todo = [(a.start + n, r) for n, r in enumerate(seg) if (a.start + n) not in done]
print(f"总 {len(seg)}｜已完成 {len(done)}｜本轮 {len(todo)}", flush=True)

def submit(idx, messages):
    body = json.dumps({"model": a.model, "messages": messages,
                       "max_tokens": a.max_tokens, "temperature": 0}).encode()
    req = urllib.request.Request(a.url, data=body, headers={"Content-Type": "application/json"})
    t0 = time.time()
    try:
        with urllib.request.urlopen(req, timeout=1800) as r:
            d = json.load(r)
        return {"idx": idx, "answer": d["choices"][0]["message"]["content"] or ""}, time.time() - t0, d["usage"]["completion_tokens"]
    except Exception as e:
        return {"idx": idx, "error": str(e)[:150]}, time.time() - t0, 0

t0 = time.time(); tok_sum = 0; ok = err = 0
f = out.open("a", encoding="utf-8")
with ThreadPoolExecutor(max_workers=a.concurrency) as ex:
    futs = {ex.submit(submit, i, r["messages"]): i for i, r in todo}
    for k, fut in enumerate(as_completed(futs), 1):
        rec, el, ntok = fut.result()
        f.write(json.dumps(rec, ensure_ascii=False) + "\n"); f.flush()
        tok_sum += ntok; ok += "error" not in rec; err += "error" in rec
        if k % 20 == 0 or k == len(todo):
            el2 = time.time() - t0
            print(f"{k}/{len(todo)} ok={ok} err={err} 聚合 {tok_sum/el2:.0f} tok/s", flush=True)
f.close()
print(f"DONE {a.out} 用时 {(time.time()-t0)/60:.1f} 分钟", flush=True)
