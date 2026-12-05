# scripts —— 可直接用的通用评测脚本

不绑定模型、不绑定领域、不绑定端点。只要数据符合下面的契约，四个脚本就能跑完整流程。

## 数据契约

**金标 `gold.jsonl`**（每题一行）

```json
{"id":"q1","question":"...","gold_answer":"...","evidence":["..."],
 "answerable":true,"category":"工艺","facts":["45℃"]}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `id` | 是 | 全局唯一，用于断点续跑与对齐 |
| `question` | 是 | 用户原话 |
| `gold_answer` | 可答时必填 | 参考答案；拒答题留空 |
| `evidence` | 可答时必填 | 支撑答案的原文片段（拼「有资料」模式） |
| `answerable` | 拒答题必填 false | 缺省按 true |
| `category` | 建议 | 分层抽样与分领域统计用 |
| `facts` | 可选 | 数字+单位事实点，缺省则该题不参与事实召回 |

**模型输出 `preds.jsonl`**：`{"id","response","usage"(可选),"finish_reason"(可选)}`

## 四个脚本

| 脚本 | 作用 | 依赖 |
|---|---|---|
| `build_inputs.py` | 金标 → `l1.jsonl`（真证据+干扰）/ `l2.jsonl`（只给问题） | 无 |
| `predict.py` | 批量推理任意 OpenAI 兼容端点，断点续跑 | 端点 |
| `score.py` | 事实召回 / 拒答合规 / 编造数字 / 效率，不依赖裁判 | 无 |
| `judge.py` | 单裁判对照参考答案打 1–5 分（分层抽样） | 裁判端点 |
| `pairwise.py` | 成对比较复核（双向，测位置偏差） | 裁判端点 |

## 最小跑通（用云 API 验证，不依赖本地模型）

```bash
export KEY=sk-...
python3 build_inputs.py --gold gold.jsonl --out inputs --domain 半导体
python3 predict.py --base https://api.deepseek.com/v1 --model deepseek-flash \
    --api-key $KEY --thinking-disabled --in inputs/l1.jsonl --out preds/m__l1.jsonl
python3 score.py  --pred preds/m__l1.jsonl --gold gold.jsonl
python3 judge.py  --base https://api.deepseek.com/v1 --model deepseek-flash \
    --api-key $KEY --thinking-disabled --no-ct-kwargs \
    --pred preds/m__l1.jsonl --gold gold.jsonl --sample 80 --out judge.jsonl
python3 pairwise.py --pred-dir preds --suite l1 --gold gold.jsonl --models m m2 \
    --base https://api.deepseek.com/v1 --model deepseek-flash --api-key $KEY --thinking-disabled
```

## 参数要点

- **`--thinking off`（默认）**：本地 vLLM/MLX 传 `chat_template_kwargs.enable_thinking=false`。
- **`--thinking-disabled`**：DeepSeek V4 系走 `thinking.type=disabled`；不关会把推理算进 `max_tokens`，`content` 为空。
- **`--proxy`**：默认读环境变量；Python urllib 不会自动走系统代理，访问内网端点时要显式给。
- **`--max-tokens`**：先跑 20 题看截断率再定，太小会让整列报废。

## 没放进来的两个

`report.py`（表格汇总）和本目录外的排版脚本高度绑定具体报告形态，没有通用化；参考实现见 `semi/model-eval-20261204/scripts/`。
