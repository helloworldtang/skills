---
name: macstudio-train
description: 把一台 Apple Silicon Mac（Mac Studio / Mac mini，统一内存大）当局域网远程训练节点用：SSH 接线、体检 wired 内存上限、按白名单同步数据、tmux/nohup 起 MLX 训练（LoRA/QLoRA/全参）、vllm-mlx 连续批处理批量生成（14 倍于单流）、看进度、拉回产物、起只绑 127.0.0.1 的推理端点。当要在 Mac 上微调 4B~9B 模型或批量生成评测语料时使用。不用于把端口暴露公网；35B 级全参仍不可行。
license: MIT
agent_created: true
---

# Mac 远程训练节点

一台大内存 Mac 当服务器用，是性价比很高的小步迭代机：4B 随便训、9B 只做 LoRA、35B MoE 靠"总参装得下、激活只有 3B"跑得动。但它不是 Linux 服务器，坑都集中在**内存闸门**和**会话类型**上。

## 何时用 / 不用

- 用：局域网里有台 Mac，要在上面跑 LoRA/QLoRA、蒸馏出语料、起本机推理端点、拉产物回来。
- 不用：35B 级全参 SFT（≥560G 不可行）、要多人并发隔离（Mac 没有 cgroup）。
- 注意：vLLM 生态在 Apple Silicon 上有原生方案（vllm-metal / vllm-mlx，连续批处理 + 分页 KV），
  批量生成用它们而不是单流脚本；新架构模型（qwen3_5 等）需要最新 mlx-lm（Python≥3.11）。

## 一条纪律

**IP、账号、密码只存在 `~/.ssh/config` 的 `Host <别名>` 一处**；技能正文和脚本里一律只写别名。数据只走白名单目录，两端 sha256 对账。产物只拉回指定目录。这样这个 skill 可以原样分享/入库，不携带任何环境信息。

## 接线（一次性）

```bash
scripts/setup-host.sh <ip> <user> [port]   # 写 ~/.ssh/config + 收指纹 + BatchMode 验通
scripts/preflight.sh                        # 体检，见下
```

`setup-host.sh` 用 `BatchMode=yes` 验证，不会在脚本里挂住等密码；失败会打印三种常见原因（公钥没装 / 远程登录没开 / 网络不可达）。

**认证纪律**：密码不进任何文件、不进环境变量（`ps eww`、子进程 env、崩溃转储都能读到）。首选 SSH 密钥；实在只能密码时，靠 `ControlMaster`（已在 `setup-host.sh` 生成的配置里）手工登录一次后复用连接 8 小时，脚本照样能跑——密码只存在于内存里的那个 mux 连接。密钥口令这类"给钥匙的密码"才放 Keychain（`ssh-add --apple-use-keychain`）。

配置放 `~/.config/macstudio/env`（chmod 600，见 `config.example.env`）：

```bash
MACSTUDIO_HOST=macstudio          # ssh 别名
MACSTUDIO_ROOT='~/work'           # 远端工作根
MACSTUDIO_DATA_ROOTS="$HOME/datasets"   # 允许多根，冒号分隔
MACSTUDIO_SERVE_PORT=8002
```

## 体检先看什么

`preflight.sh` 打这几项，**任何一项不对都不要开训**：

| 项 | 期望 | 不对的后果 |
|---|---|---|
| `vm.global_user_wire_limit` | ≈ 75–88% 物理内存 | 大模型加载 OOM，但系统还"显示有内存" |
| `iogpu.wired_limit_mb` | 需要大模型时手工调高 | 同上 |
| `df -h /` | 模型盘够（bf16 125B 要 250G+） | 下到一半满盘 |
| `mlx` 能 import 且 `mx.default_device()` 是 GPU | 是 | 落到 CPU 上，慢 20 倍 |
| `tmux` / `rsync` 在 | 在 | 长任务断线即死 |
| 已有 `train-*` 会话 | 没有 | 两个训练互相 OOM |

## 数据闸（三道，别绕）

1. **根白名单**：`push-data.sh` 只接受位于 `MACSTUDIO_DATA_ROOTS` 下的源目录。默认拒绝任何 `*/raw/*` 路径（确需时 `MACSTUDIO_ALLOW_RAW=1`）。
2. **片段黑名单**：`.git`、`deliverables`、`*.pdf`、`.DS_Store` 由 rsync 排除；路径含 `raw/team`、`raw/customer` 直接报错退出。
3. **对账**：推完把两边 `*.jsonl` 的 sha256 排序 diff，不一致就中止——`--exclude` 写错、传输中断、远端残留旧文件，都在这一步暴露。

## 训练

```bash
scripts/train.sh --name 9b-lora-v1 \
  --model ~/models/qwen3.5-9b-4bit \
  --data ~/work/runs/v1/data \
  --iters 600 [--batch 2] [--layers 16] [--lr 1e-5] [--seq 4096] \
  [--resume adapters/9b-lora-v1/adapters.safetensors] [-- 额外参数]

scripts/train.sh ... --print     # 只打印远端将要执行的脚本，不启动（接线前先跑这个）
```

内部做四件事：**单任务锁**（有 `train-*` 会话就拒绝）、**tmux 会话**（断线不丢）、**`caffeinate -dimsu`**（不睡眠）、**日志落 `logs/<name>.log`**。远端启动脚本先 `scp` 再执行，避免多层引号把 `~` 和空格吃掉。

路径参数写 `~/…` 时**给波浪线路径加引号**（`'~/models/x'`）——不加引号发起端 shell 会先展开成本地绝对路径，远端用户名不同时就指错；引号包住的 `~/…` 会在远端展开成远端 `$HOME`。

## 看 / 拉 / 端点

```bash
scripts/status.sh                     # tmux 会话 + 进程 + vm_stat + 末 15 行日志
scripts/pull.sh adapters/<name> ./out  # 只拉 safetensors/jsonl/json/log/md
scripts/serve.sh start ~/models/x     # mlx_lm.server 只绑 127.0.0.1:8002
ssh -N -L 8002:127.0.0.1:8002 <别名>  # 外部访问走隧道，不开 0.0.0.0
```

## 能训多大（统一内存 256G 的实测口径）

峰值 ≈ 权重 + 激活(∝ batch×seq) + 优化器 + 20% 余量；seq 4096、bs 2–4、开梯度检查点，±30% 误差。

| 模型 | bf16 权重 | LoRA bf16 峰值 | QLoRA 4bit 峰值 | 全参 bf16 |
|---|---:|---:|---:|---|
| 4B 稠密 | 8G | 18–28G | 8–12G | ~70G 可行 |
| 9B 稠密 | 18G | 45–75G | 18–28G | ~180G 临界，不建议 |
| 35B-A3B MoE | 70G | 105–140G | 45–70G | ≥560G 不可行 |

框架选型：`mlx-lm`（官方，LoRA/DoRA/全参）+ `mlx-lm-lora`（QLoRA 4/6/8bit、DPO、断点续训，覆盖 MoE 与混合线性注意力架构）。要 **PEFT 原生格式** adapter（免转换直接给 vLLM）才用 `torch(MPS)+peft`——慢一档但格式通用。MLX 存的 adapter 不是 PEFT 目录，**上线前必须 `mlx_lm.fuse` 合并**。

## 连续批处理生成（vllm-mlx）——批量评测生成的首选

单流解码在 Apple Silicon 上是**带宽瓶颈**（9B bf16 权重 18G，每 token 全量过一遍权重 → 理论上限 ≈ 带宽/权重）。
**并发批处理是唯一正解**：vllm-mlx 提供连续批处理 + 分页 KV 缓存，M5 Ultra 实测 9B bf16：

| 方式 | 聚合吞吐 |
|---|---:|
| 单流 bf16 | ~25 tok/s |
| 3 个单流进程并发 | ~120 tok/s（互抢 GPU，聚合几乎不涨） |
| **vllm-mlx 8 并发 + paged cache** | **349 tok/s** |
| vllm-mlx 12 并发 | **541 tok/s** |

### 安装（在 Mac 上执行）
```bash
# 注意：mlx-lm 版本窗口 [0.31.3, 0.32)；qwen3_5 架构需要较新 mlx-lm + Python≥3.11
/opt/homebrew/bin/python3 -m venv ~/work/venv-vlm && ~/work/venv-vlm/bin/pip install vllm-mlx
```
装好后把 `MACSTUDIO_VLLM_PYTHON=~/work/venv-vlm/bin/python` 写进发起端 `~/.config/macstudio/env`（见 `config.example.env`）。

### 起服务（这两个脚本在 Mac 本机跑，不是 ssh 包装——先从发起端拷过去）
```bash
ssh $MACSTUDIO_HOST 'mkdir -p ~/work/bin'
scp scripts/serve-vllmmlx.sh scripts/gen-batch-driver.py $MACSTUDIO_HOST:~/work/bin/
```
```bash
# 以下都在 Mac 上跑：
~/work/bin/serve-vllmmlx.sh ~/work/models/<模型> 8002   # --continuous-batching --use-paged-cache
```

### 批量评测生成（在 Mac 上执行）
```bash
~/work/bin/gen-batch-driver.py --url http://127.0.0.1:8002/v1/chat/completions \
  --model <模型路径> --input <评测集.jsonl> --out <answers.jsonl> \
  --concurrency 12 --max-tokens 3072
```
数据格式 `{"messages":[...]}`；断点续跑（有效答案自动跳过）；错误行落盘不阻塞。

### 新架构模型（qwen3_5 等）的环境陷阱
- 系统 Python 3.9 装不上新 mlx-lm → 用 Homebrew Python（≥3.11）建独立 venv
- mlx-lm 0.32 与 vllm-mlx 0.6 依赖冲突（vllm-mlx 要 mlx-lm<0.32）→ **分两个 venv**：
  训练用 venv（新 mlx-lm），推理服务用 venv-vlm（mlx-lm 0.31.3 + vllm-mlx）

### 训练 / 生成互斥纪律
训练前**必须停掉同机推理端点**（占 wired 内存的头号杀手）：
QLoRA iter40 与全参 iter540 两次 OOM（`kIOGPUCommandBufferCallbackErrorOutOfMemory`）
都是"训练峰值 + 端点常驻"叠加导致。判分前再重启端点。

### 生成提速检查单（按收益排）
1. 连续批处理（vllm-mlx / vllm-metal）——已实证 14 倍
2. 并发数调到 16~24（vllm-mlx 论文：16 并发聚合 4.3 倍，未到顶）
3. 生成用 4bit 量化副本（权重 18G→4.7G；`mlx_lm convert -q`；评测生成可接受）
4. CMMLU 类短答任务 max_tokens 降到 512
5. 训练侧：batch 1→4（端点停机后显存足够）、预分块 >4096-token 长样本（OOM 元凶）、
   MLX flash attention（同等显存训练上下文 2.9 倍）、多机 `mlx.launch` 数据并行（N 台 ≈ N 倍）

## 端到端示例：新机器从零到一次完整评测（全部命令）

```bash
# 1) 接线（一次性）
scripts/setup-host.sh <ip> <user> [port]
scripts/preflight.sh                       # 任何一项不对都不要往下走

# 2) 环境（一次性，新架构模型如 qwen3_5 需两步）
#    训练 venv：Python≥3.11（Homebrew python3）+ 最新 mlx-lm
ssh $MACSTUDIO_HOST '/opt/homebrew/bin/python3 -m venv ~/work/venv-train && \
  ~/work/venv-train/bin/pip install mlx-lm'
#    推理 venv：vllm-mlx（要 mlx-lm [0.31.3,0.32)，与上面分开）
ssh $MACSTUDIO_HOST '/opt/homebrew/bin/python3 -m venv ~/work/venv-vlm && \
  ~/work/venv-vlm/bin/pip install vllm-mlx'
#    两个解释器写进发起端 ~/.config/macstudio/env（MACSTUDIO_PYTHON / MACSTUDIO_VLLM_PYTHON），
#    训练/起端点前先停旧端点（互斥纪律）；vllm-mlx 服务脚本自带 nohup，不依赖 tmux

# 3) 基座与数据
#    基座：hf-mirror 可达时 snapshot_download 到 ~/.cache/huggingface（bf16 训练 / 4bit 生成）
#    训练数据与评测集都走白名单：scripts/push-data.sh <本地目录> <远端相对路径>

# 4) 训练（LoRA/QLoRA/全参；全参加 -- --fine-tune-type full）
scripts/train.sh --name <run> --model <基座路径> --data ~/work/data/<名> \
  --iters 937 --batch 1 --lr 1e-5 --seq 4096 -- --fine-tune-type full
#    训练前停掉同机推理端点（互斥纪律）；崩溃后 --resume <checkpoint> 续训

# 5) 全参权重落盘融合（fine-tune full 时 checkpoint 只含可训参数，需按参数名合并回基座）
#    照本文「全参权重落盘融合」一节的代码段执行

# 6) 批量生成评测答案（两个脚本拷到 Mac 本机跑，见「起服务」一节）
ssh $MACSTUDIO_HOST 'mkdir -p ~/work/bin'
scp scripts/serve-vllmmlx.sh scripts/gen-batch-driver.py $MACSTUDIO_HOST:~/work/bin/
ssh $MACSTUDIO_HOST 'pkill -f "mlx_lm[.]server" || true; ~/work/bin/serve-vllmmlx.sh ~/work/models/<fused> 8002'
ssh $MACSTUDIO_HOST '~/work/bin/gen-batch-driver.py --url http://127.0.0.1:8002/v1/chat/completions \
  --model ~/work/models/<fused> --input ~/work/data/eval_in/<评测集>.jsonl \
  --out ~/work/eval_out/<名>.jsonl --concurrency 12'

# 7) 产物拉回
scripts/pull.sh eval_out ./out

# 8) 判分与迭代
#    在发起端（有判官端点的机器）判分 → 决定下一轮训练 → 回到第 4 步
```

## 全参权重落盘融合（权重融合环节，fine-tune full 专用；LoRA 用 fuse 即可）

`--fine-tune-type full` 的 checkpoint 文件只含可训参数（3,459M/8,953M = 38.6%——VL 塔/部分层被冻结），
**不能直接当完整模型用**，需把权重按参数名合并回基座：
```python
# 在 Mac 上跑（venv-train 解释器；核心 12 行，<基座路径>/<checkpoint>/<输出目录> 按实际填）
import mlx.core as mx
from mlx_lm import load
from mlx_lm.utils import save_model
from mlx.utils import tree_flatten, tree_unflatten
# 坑：safetensors.numpy 读 bf16 报 TypeError，读 checkpoint 一律用下面的 mx.load

model, tok = load(base_path)
params = dict(tree_flatten(model.parameters()))
weights = mx.load(ckpt_file)               # mx.load 原生支持 bf16
for k in params:
    if k in weights: params[k] = weights[k]
model.update(tree_unflatten(params))
mx.eval(model.parameters())
save_model(out_dir, model)                 # 再把 tokenizer/config 从基座拷进来
```
三个坑：①safetensors.numpy 读 bf16 报 TypeError → 用 mx.load；②save_model 只存权重，
tokenizer/config 要手动拷；③mlx-lm fuse 只认目录型 adapter，full 单文件会 NotADirectoryError。

## 网络断连与探活纪律

- 探活用 python socket + settimeout(5)；`nc -z` 对关机主机会挂 20 分钟
- SSH 走代理时：`ProxyCommand nc -X connect -x 127.0.0.1:7897 %h %p`（写进 ~/.ssh/config 别名段）；
  回内网后记得删掉，否则直连路由被代理劫持报 `Connection closed by UNKNOWN port 65535`
- 训练进程是否随 SSH 断连被杀取决于启动方式：**启动一律 nohup … & disown 或 tmux**；
  崩溃恢复用 `--resume <checkpoint>`


## ⚠️ 后台任务必须防睡眠（血泪教训，2026-12-09）

Mac 在 idle 后会**自动睡眠**，所有后台 nohup 任务会**静默中断**（SSH 变不可达、训练/生成全停）。
纯 `nohup ... & disown` **不够**——必须防睡眠：

```bash
# 方式 1：caffeinate 包裹（推荐，命令级）
caffeinate -dimsu <你的训练/生成命令>

# 方式 2：全局防睡眠（长任务）
sudo pmset -a sleep 0 disablesleep 1    # 需 sudo，写进系统
# 或
caffeinate -dimsu -t 28800 &  # 8 小时防睡眠守护

# 方式 3：launchd 常驻（无人值守）
```

**实测**：2026-12-09 训练测试段用 `nohup ... & disown` 但没 caffeinate，
跑完 idle 后 Mac 睡眠，SSH 不可达、后续补训链全部中断。
**教训**：任何后台长任务（训练/批量生成）启动前，先确认 caffeinate 或 pmset 防睡眠在位；
搬动机房后第一件事也是确认 `pmset -g` 里 sleep=0 或 caffeinate 守护在跑。

## 探活与唤醒

- 睡眠的 Mac：SSH 超时 + ping 丢包 100%，**无法远程唤醒**（除非配 WoL 或物理按键）
- 用 python socket + settimeout(5) 探活（nc -z 对睡眠主机会挂 20 分钟）
- 任务断了别慌：checkpoint/断点续跑都在，唤醒后 resume 即可，不丢进度

## 四个 Mac 特有坑

1. **wired 上限不是物理内存**：默认 ~75%（256G 机器约 192G）。`sudo sysctl -w iogpu.wired_limit_mb=225280` 调到 200–225G；设满会 kernel panic。
2. **FileVault 与自动登录互斥**：开了 FileVault，重启后停在预启动解锁，SSH 根本起不来。无人值守要么接受"重启要人到现场"，要么重启前 `sudo fdesetup authrestart`。
3. **SSH 会话是 Background launchd domain，没有 Aqua**：多数 Metal 调用没事，个别初始化拿不到 device。稳妥做法是开自动登录 + `sudo launchctl asuser $(id -u) <命令>`。
4. **系统会自己重启**：`sudo softwareupdate --schedule off`、`sudo pmset -a sleep 0 autorestart 1`；Mac 没有 IPMI，彻底断电只能靠智能插座。

## 失败处理

- 连不上：`ssh -v <别名>` 看卡在认证还是网络；再看 2/3 两条。
- OOM：先降 `--batch` / 开 `--grad-checkpoint`，最后才动系统上限。
- 训练断：`--resume` 续，别从头来。
- 端点慢：确认没和训练抢内存——训练机不要同时当评测/裁判端点，判分会漂、训练会掉速。
