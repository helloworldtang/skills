---
name: macstudio-train
description: 把一台 Apple Silicon Mac（Mac Studio / Mac mini，统一内存大）当局域网远程训练节点用：SSH 接线、体检 wired 内存上限、按白名单同步数据、tmux 里起 MLX LoRA/QLoRA 训练、看进度、拉回 adapter、起只绑 127.0.0.1 的推理端点。当要在 Mac 上微调 4B~35B 模型、或无头远程跑训练任务时使用。不用于 CUDA 集群、不用于把端口暴露公网、不替代云 GPU 做大模型全参训练。
license: MIT
agent_created: true
---

# Mac 远程训练节点

一台大内存 Mac 当服务器用，是性价比很高的小步迭代机：4B 随便训、9B 只做 LoRA、35B MoE 靠"总参装得下、激活只有 3B"跑得动。但它不是 Linux 服务器，坑都集中在**内存闸门**和**会话类型**上。

## 何时用 / 不用

- 用：局域网里有台 Mac，要在上面跑 LoRA/QLoRA、蒸馏出语料、起本机推理端点、拉产物回来。
- 不用：要全参 SFT 几十 B 的模型（显存不够）、要 CUDA 生态（vLLM/DeepSpeed/bitsandbytes 在 Apple Silicon 上不存在）、要多人并发（Mac 没有 cgroup）。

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

## 看 / 拉 / 端点

```bash
scripts/status.sh                     # tmux 会话 + 进程 + vm_stat + 末 15 行日志
scripts/pull.sh runs/v1/adapters ./out # 只拉 safetensors/jsonl/json/log/md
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
