# skills

Agent skill 合集，按 **Agent Skills 标准约定**（目录 + `SKILL.md` + YAML frontmatter）编写。skill 本质是一份结构化 Markdown 操作规程，各环境按下表安装即用。

## Skills

| Skill | 说明 |
|---|---|
| [problem-driven-article](./problem-driven-article/) | 技术问题解决型分享文的九段叙事结构：围绕一个具体问题点用假设/方案递进链推进，而非平铺知识点。含单一中心三律（一篇文章一个中心问题/概念黑箱化/陌生概念预算）、标题判据（不剧透答案、数字必兑现）、写作红线（实测值不冒充、安全网不是效果证据）。 |
| [article-coauthoring](./article-coauthoring/) | 成文写作的协作流程三关：挖料（info dump + 补洞问题）→ 逐节选材后写（含叙事框架选型表：按听众状态六框架对号入座；先圈选内容点再动笔，反馈即学偏好）→ 盲测验收（零上下文 sub-agent 只读成稿答读者问题，抓"作者以为讲清了其实没讲清"）。管写作推进过程，文体骨架引用结构 skill。 |
| [article-deslop](./article-deslop/) | 中文文章发布前的去 AI 腔门禁，三层递进：确定性四规则（套话密度>5处/千字、开头套路五前缀、句长变异系数<0.35、连续三段同首词）+ 审稿四问（活人思考/信息增益/对话感/共鸣入口）+ 写作红线拦截。只统计散文防误伤，只提醒不阻断，改不改作者拍板。 |
| [story-spine-writing](./story-spine-writing/) | 技术公众号故事主线写作法：一条主线（人物+决定+障碍序列）+ 三关一清算结构（挫→爽→智→收获感），技术藏进剧情、数字配参照系、北极星=分享率。同系列实测故事体分享率≫清单体。含立场二选一（主人公是我 vs 读者是英雄）与 AI 初稿固定病灶手术清单（爱编数字/偷下一篇素材/立场漂移/技术细节错）。 |
| [exomind-article](./exomind-article/) | 通过 ExoMind 写作引擎从知识库素材 + 号调性一键生成公众号文章草稿（`exomind draft new`），含草稿管理与投递链路。必读坑：公众号正文不支持外部超链接，参考段必须「来源名 + 明文 URL」逐行入正文。前置依赖 exomind CLI + 服务端。 |
| [minigame-event-report](./minigame-event-report/) | 微信小游戏/小程序自定义事件（`wx.reportEvent`）在 We分析 的注册全流程：实测验证的操作路径、平台契约（属性全局唯一/默认属性/T+1）、事件与属性清单模板、新增埋点 checklist。 |
| [wechat-article-images](./wechat-article-images/) | 公众号文章正文配图的 API 全链路：本地图片经 yyps app 通道传微信永久素材拿 mmbiz URL，直接内嵌 Markdown 投递草稿箱；含 multipart 参数契约（nonce/expires_at）、admin 与 app 通道鉴权边界、外链图被过滤的根因。 |
| [video-platform-adapt](./video-platform-adapt/) | 一条录屏 → 视频号 / 小红书 / B站可直发成片：素材体检（VFR、响度、尾部录制事故、黑边）、裁切取舍、两遍法响度归一化、开场卡、六项成片验收。带四个脚本 + `doctor.py` 自检，纯本地、无 API key。 |
| [audio-debug](./audio-debug/) | macOS UI 音效排障："响了两声/像回音/多了一声 beep"先别怀疑事件双触发——录音 + 包络声爆检测 + 包络域互相关 + 系统音击数指纹表（Pop 本身就是双击结构这类冷知识）。带 record.sh / analyze.py，纯本地 ffmpeg + numpy。 |
| [wechat-open-web-login](./wechat-open-web-login/) | 网站接入「微信开放平台网站应用登录」（PC 快捷登录+扫码，mp.weixin.qq.com 同款页内卡片）：qrconnect 参数表（stylelite=1 必带否则永远旧版二维码 / self_redirect 仅 iframe / fast_login=0 须拼在 #wechat_redirect 前）、iframe allow=local-network-access 委托、X-Frame SAMEORIGIN 前置、state TTL≥30min（微信码 6 分钟过期+iframe reload 不换 state）、接棒病历（中转页不落 SPA 路由 / 站内登录必须走 App.handleLogin 否则空菜单）、九场景真机验收矩阵与排障速查表。 |
| [minimal-repro](./minimal-repro/) | 最小复现装置排障法：复杂系统里的局部小问题（音效/渲染/崩溃/时序），新建单文件项目只复刻嫌疑机制主链路做隔离验证，复现=坐实可快修，未复现=排除转怀疑。含驱动方式选型（CGEvent 需辅助功能权限且静默失败 vs 进程内 sendEvent 免权限）与 AppKit harness 模板。 |
| [qwen-flash-125b-megatron-sft](./qwen-flash-125b-megatron-sft/) | Qwen3.8-Flash-Next 125B 在 4×A800/H20 80G 上微调全流程：Megatron 栈七坑速查、专家层 TP4/ETP4 显存公式、PLE 卸载 CPU、flash-attn cxx20/transformer_engine 编译修复、训练保存排障。少卡微调该模型或 swift/mcore/TE/flash-attn 版本错配报错时用。2026-11-22 全程实证。 |
| [python-code-style](./python-code-style/) | Python 代码风格与文档规范：格式化工具（ruff/black）一次配置自动执行、命名约定、docstring 写法、类型标注与 linter（ruff/mypy/pyright）配置基线。写新代码、review 风格、配 lint 或制定团队规范时加载。原为 `~/.agents/skills/` 本地软链资产，2026-11-28 收入本仓做持久备份。 |
| [node-code-style](./node-code-style/) | Node.js/TypeScript 代码规范：ESLint 9 flat config + Prettier 3 + typescript-eslint（业界主流栈，工具各司其职不打架）、strict TS 拒绝 `any`、async/await 与带 `cause` 的错误处理、命名/导入排序/项目布局基线。写新代码、review 风格、新 TS 项目建立规范时加载。原为 `~/.agents/skills/` 本地软链资产，2026-12-09 收入本仓做持久备份。 |
| [minigame-code-style](./minigame-code-style/) | 微信小游戏生产级代码规范：按小游戏封闭环境（纯 JS/CommonJS/无构建）裁剪的 ESLint flat config（`sourceType: 'commonjs'` + `wx` 全局手写、`packOptions.ignore` 排开发期文件）、组合注入单类宿主、开放数据域隔离、`wx.*` 全降级、资源池化等 9 条架构约束与新项目四件套。写/审小游戏 JS、搭新小游戏项目时加载。原为 `~/.agents/skills/` 本地软链资产，2026-12-09 收入本仓做持久备份。 |
| [tencent-deploy](./tencent-deploy/) | 向腾讯云轻量(Lighthouse)/CVM 发版与远程执行的稳定流程：SSH 直连与 TAT（`tccli tat`，轻量/CVM 通用）双通道，凭证走 gitignored `.env.local`（set -a source，不进 git 不进日志）；二进制 `.new`+原子 mv 防 ETXTBSY、md5 闸门、失败自动回滚 `.bak`；TAT 三坑（本地文件引用必空/内联输出可能为空/hang 被杀留锁）。带 `deploy-binary.sh`（环境变量驱动全流程）与 `tat-run.sh`（base64+轮询回读+本地引用 lint）两个实测脚本。 |
| [lark-whiteboard-arch](./lark-whiteboard-arch/) | 用 `lark-cli` + 飞书画板画应用架构图/泳道图/时序图并写进文档：DSL(JSON)→whiteboard-cli 转 OpenAPI→`whiteboard +update` 写入画板，写前 `--check` 做几何体检（溢出/重叠）并出 PNG 目视复核。含分层架构图生成器（1920×1080 画布、横带+右侧支撑列、汇总箭头）、泳道图网格数学（同阶段严格同 x）、18 条实测坑（`--overwrite`/幂等 token/预览只出 jpg/block id 会变/`waypoints` 转 openapi 失效/16:9 要减 48px 外边距）。三个脚本：`render.sh` / `publish.sh` / `new-board.sh`。 |
| [macstudio-train](./macstudio-train/) | 把大内存 Mac 当局域网远程训练节点：SSH 别名接线（IP/账号只存 `~/.ssh/config`，skill 本身零环境信息）、wired 内存上限这道隐形闸门、按数据根白名单同步 + 双端 sha256 对账、tmux+caffeinate+单任务锁起 MLX LoRA/QLoRA、端点只绑 127.0.0.1。含 4B/9B/35B-A3B 三档显存口径与 4 个 Mac 特有坑（FileVault 卡住 SSH、Background 会话无 Aqua、无 IPMI、自动更新重启）。 |
| [training-report](./training-report/) | 训练/评测收官后给管理层的一页报告：**结论摘要先行**（验收结论/原因/收获/下一步四行，只读它也能全懂）、**目标链三层讲透**（最终目标→中期目标→本轮小目标，这段不怕细就怕讲清——让不了解计划的领导 30 秒定位本轮位置）、**名词权衡七规则**（影响结论的必解释、业务语言优先、预答追问"为什么是 Top‑2 不是 Top‑1"、数字口径带清）、每个数字可溯源。含 KEV‑4B 第七轮实战范例（未达标报告的刻度错位根因写法：−11.63 分不代表效果变差）。一轮训练收官要向未参与的领导同步时用。 |

## 安装

先 clone：

```bash
git clone https://github.com/helloworldtang/skills.git
cd skills
```

**WorkBuddy / 通用 skill 目录（推荐软链，改仓库即生效）**

```bash
ln -s "$(pwd)/<skill目录名>" ~/.workbuddy/skills/<skill目录名>
```

**Claude Code（全局，触发词自动加载）**

```bash
# 推荐软链：仓里改完即生效，不用重新拷贝
ln -s "$(pwd)/<skill目录名>" ~/.claude/skills/<skill目录名>
# 或拷贝安装（更新需重新拷）
cp -r <skill目录名> ~/.claude/skills/
```

**Claude Code（项目级，只对该仓库生效）**

```bash
cp -r <skill目录名> <你的项目>/.claude/skills/
```

**Cursor**

```bash
# 放入项目规则目录，Cursor 会随项目加载
cp <skill目录名>/SKILL.md <你的项目>/.cursor/rules/<skill目录名>.md
```

**其他 AI 助手 / 任意 agent**

`SKILL.md` 就是普通 Markdown，两条路任选：
- 把文件内容粘进你所用工具的 system prompt / 自定义指令
- 作为项目文档放仓库里，对话中让 agent 「按 docs/minigame-event-report/SKILL.md 的流程执行」

带 `scripts/` 的 skill（如 `video-platform-adapt`）安装后先跑自检，缺什么一目了然：

```bash
python3 ~/.workbuddy/skills/video-platform-adapt/scripts/doctor.py
# 想确认不只是依赖在、链路真的通（用合成素材跑一遍，约 20 秒）：
python3 ~/.workbuddy/skills/video-platform-adapt/scripts/doctor.py --demo
```

## 使用

Claude Code 环境装好后，对话出现触发词（「注册事件」「埋点上报」「reportEvent 没数据」）自动加载，也可显式 `/minigame-event-report` 调用；其他环境由你或你的 agent 按上文方式挂载后引用。

## 约定

- 每个 skill 一个目录，入口为 `SKILL.md`（YAML frontmatter：`name` + `description`，`description` 写清触发时机）。
- skill 内容含**实测日期戳**的后台 UI 路径，界面漂移时以用户实际截图为准并回溯更新——欢迎提 PR 修正过时路径。
- 通用内容与项目专属数据分离：事件清单等资产以「模板 + 示例」形式提供，装走后替换成自己项目的数据。
- **自包含边界**：知识型依赖（接口契约、参数表、坑）内联在 skill 里；工具型依赖（ffmpeg、curl、别的 skill）只声明版本与来路，**不内联本体**；环境资产（服务地址、API key、账号）**一律不进仓**，只写存放路径。
- **自检可诊断**：带 `scripts/` 的 skill 必须提供一条自检命令，标准是「装完跑一条命令就知道缺什么、卡在哪」，而不是「装了就跑」。典范见 `video-platform-adapt/scripts/doctor.py`。

## License

[MIT](./LICENSE)
| [llm-model-eval](./llm-model-eval/) | 多模型垂域能力横评：题源锁定与可审计性、开卷/闭卷双模式、确定性指标与 LLM 裁判分工、单裁判 + 95% CI、成对比较复核、按证据强度分档。含 12 条实战踩坑（混用裁判不可横比、max_tokens 截断、同源自评、代理绕过、thinking 占满 token 等）。两模型以上选型或要回答“选哪个上生产”时用。 |
