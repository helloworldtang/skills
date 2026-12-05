---
name: tencent-deploy
description: 向腾讯云轻量应用服务器(Lighthouse)与 CVM 发版/部署/远程执行的稳定流程。当用户要往云机部署服务或二进制、重启 systemd、经 TAT 跑远程命令、传文件上云机，或提到 release.sh/sshpass/原子替换/发版脚本/.env.local 时使用。核心做法：凭证走 gitignored 本地 env 文件（不进 git 不进日志）；二进制 .new+原子 mv 防 ETXTBSY；md5 闸门前后对账；失败自动回滚留 .bak。带 deploy-binary.sh / tat-run.sh 两个实测脚本。不负责 COS 对象操作、DNS/证书、K8s。
license: MIT
agent_created: true
---

# 腾讯云轻量/CVM 发版：两条通道 + 原子替换标准流

## 通道选择

- **SSH 直连**（默认）：机器可达且有凭证。`sshpass -e` 读 `SSHPASS` 环境变量，或机器已配 ssh key（推荐 `ssh-copy-id` 配好后去掉 sshpass 依赖）。
- **TAT（腾讯云自动化助手）**：SSH 被权限层拦、密码不可得、或要批量跑多实例时。凭证 = tccli profile（`~/.tccli/`），单命令跑轻量与 CVM 通用。
- 本机坑：OpenSSH ControlMaster 复用报 `hostname contains invalid characters`——**不复用 mux，每条命令直连**。

## 凭证纪律（不暴露敏感信息的落地法）

- 凭证放项目 `deploy/.env.local`（`.gitignore` 的 `*.local` 必须覆盖到它），`chmod 600`；脚本开头自动 source：

```bash
ENV_FILE="$(dirname "$0")/.env.local"
[ -f "$ENV_FILE" ] && { set -a; . "$ENV_FILE"; set +a; }
```

- 常驻任务（launchd）用 plist 的 `Setenv` 注入环境变量。
- tccli 一律显式 `--profile <名>`，凭证留在 `~/.tccli/<名>.credential`。
- 红线：明文密码不进 git、不 `echo`、不进 `curl -H`、不进进程可见参数；发布/提交前跑一遍敏感扫描：

```bash
grep -rn 'SSHPASS\s*=\|sk_live\|password\s*=\s*["'"'"']' --exclude-dir=node_modules --exclude-dir=target . | grep -v '\.env\.local'
```

## 二进制发版标准流

直接用 `scripts/deploy-binary.sh`（环境变量驱动，全部步骤实测）：

```bash
HOST=root@<地址> LOCAL_BIN=./app REMOTE_BIN=/opt/app/app \
SERVICE=myapp HEALTH_URL=http://127.0.0.1:8080/health \
  bash deploy-binary.sh
```

流程：可达性检查 → 备份 `.bak` → 管道直传 `.new` → 防空校验 → **md5 闸门** → 原子 `mv` → `systemctl restart` → 健康自检（失败自动回滚 `.bak`）。

背后三个硬机制，手写发版脚本时不可省：

1. **ETXTBSY**：运行中的二进制不能原地覆写，必须先传 `.new` 再 `mv` 原子替换；替换前 `test -s .new` 防空文件（gunzip 改名类事故的源头）。
2. **md5 闸门**：本地/远端对账后才替换；传输通道再顺也会静默截断。
3. **回滚位**：`.bak` 永留，新版本线上验收通过前不清上一代备份。

另有两个**真实事故级坑**（2026-12-05 生产 502 换来的）：

- **`.new` 必须 `chmod +x` 后再 mv**：`cat > .new` 默认 0644 无执行位，mv 覆盖后二进制 0644，systemd 起不来报 `203/EXEC Permission denied`。老脚本管道里有 chmod，重写时丢了就翻车。
- **systemd 启动限流**：连败 5 次触发 `Start request repeated too quickly`，此时连回滚后的好二进制都起不来。restart 前先 `systemctl reset-failed <svc>`；回滚脚本里也要带这一句。
- 附带：连续多次 SSH 连接可能瞬时被拒（`Permission denied` 波动），隔几秒重试即可，别急着改凭证。

## TAT 远程执行

直接用 `scripts/tat-run.sh <instance-id> <脚本文件> [timeout秒]`（内部即下面三步）：

```bash
B64=$(base64 -i script.sh | tr -d '\n')
tccli tat RunCommand --profile exomind-sh \
  --Content "$B64" --InstanceIds '["lhins-xxxx"]' --CommandType SHELL --Timeout 60
# 返回 InvocationId，然后轮询（Filters 必须是数组；状态字段是 TaskStatus；输出在 TaskResult.Output，base64）：
tccli tat DescribeInvocationTasks --profile exomind-sh \
  --Filters '[{"Name":"invocation-id","Values":["<InvocationId>"]}]'
```

实例 ID：轻量 `lhins-`、CVM `ins-`，同一命令通用。实测坑：

1. **本地文件引用必空**：脚本在服务器执行，`$(cat 本地路径)` 得空包。动态值先内联进脚本再 base64（tat-run.sh 内置 lint 拦截）。
2. **内联输出可能为空**：账号未配 COS 输出角色时 Output 字段拿不到。脚本里把关键结果同时落盘到固定路径，读不到就走读回通道（写进 web 可读目录再公网 curl 拉回）。
3. **hang 会被 Timeout 杀并留锁**：certbot 无 email 交互首跑即此下场，重跑前先清锁残留（`flock` 文件、`.certbot.lock`）。
4. **bash 3.2（macOS 自带）两个坑**：`set -u` 下空数组 `"${arr[@]}"` 展开报 unbound——用字符串变量代替数组参数透传；变量紧邻中文全角标点（如 `$INV，`）会把标点字节并入变量名报 unbound——一律写 `${INV}`。
5. **回读契约**：`--Filters` 必须传**数组**（`[{"Name":"invocation-id","Values":[...]}]`，单对象报 `'str' object has no attribute 'get'`）；状态字段是 **TaskStatus**（非 TaskState）；输出在 **TaskResult.Output**（base64），ExitCode 也在 TaskResult 里。
6. **agent 资源**：tat_agent 实测 RSS 12.5MB、磁盘 ~47M，轻量机器可放心装（官方安装脚本，`systemctl disable --now tat_agent` 可干净移除）。

## 文件传输

- 小文件：base64 内进 TAT 脚本 `echo <b64> | base64 -d > 目标`。
- 大文件：SSH 管道直传 `cat 本地 | ssh host 'cat > 远端.new'`，配 md5 闸门。
- 传输前在本地 `curl -w '%{time_total}'` 测源（按量计费机上下载等待=纯成本）。

## 长任务与断连

平台代理会闪断：长任务一律 `setsid nohup <命令> > 日志 2>&1 &` 脱离会话，日志落盘；结束后确认进程退出。

## 边界与红线

- **跨服务边界先声明**：共享 nginx、同机其他服务的配置，改动前先向用户报方案获准；改前留 `.bak`。
- **重启只动目标**：只 `systemctl restart <目标 SERVICE>`；判断状态用 `systemctl is-active` 退出码，不用 `grep -c` 数日志行（计数语义易错且会误触发重启）。
- 无人值守跑重任务前，先确认机器上没有同类任务在跑。
