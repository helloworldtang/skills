---
name: lark-whiteboard-arch
description: 用 lark-cli + 飞书画板画「应用架构图 / 泳道图 / 时序图」并写进飞书文档或独立画板。当用户要求画应用架构图、系统架构图、分层图、跨系统泳道图、时序图，或要把图插进飞书文档/画板、提到 lark-cli whiteboard、whiteboard-cli、画板 token（wbcn…/board token）时使用。核心做法：先本地渲染 PNG 自查，再转 OpenAPI 节点写入画板；DSL 走 whiteboard-cli，时序图走 mermaid，写板必须带 --overwrite 与幂等 token。不负责 Figma/PPT 出图、文档正文改写、飞书表格与 Base。
license: MIT
agent_created: true
---

# 飞书画板出图：应用架构图 / 泳道图 / 时序图

一句话：**图先在本地渲染出来看过，再写进画板**。飞书画板是无限画布，写入是"重放节点"，不是塞一张图片——所以改图 = 重新生成 DSL 再覆盖写入。

## 0. 前置检查（30 秒）

```bash
lark-cli --version                      # ≥ 1.0.x
lark-cli auth status --verify           # 必须是已登录的 user 身份
npx -y @larksuite/whiteboard-cli@^0.2.13 -v   # ≥ 0.2.13
```

- 身份一律显式 `--as user`（bot 只能写 bot 自己的资源）。
- `whiteboard-cli` 负责 **DSL/mermaid → PNG 预览** 与 **→ OpenAPI 节点 JSON**；`lark-cli` 负责 **节点 JSON → 画板**。
- 两者之间只认 OpenAPI JSON 这一个中间格式。

## 1. 选型：先定图的类型，再定输入格式

| 图类型 | 输入格式 | 走哪条路 |
|---|---|---|
| 应用架构图 / 分层图 / 泳道图 / 对比图 / 组织架构图 / 里程碑 | **DSL（JSON）** | `scripts/render.sh` + `scripts/publish.sh`（`--input_format raw`） |
| 时序图 / 思维导图 / 类图 / 饼图 / 甘特图 | **mermaid（.mmd）** | 同上命令，`whiteboard-cli` 会自己转 |
| 用户明确给了 PlantUML/SVG | 原样写 | `lark-cli whiteboard +update --input_format plantuml\|svg` |

判据：**布局要不要精确控制**。要（分层横带、网格对齐、泳道）→ DSL；不要（时序、拓扑）→ mermaid。

> mermaid 的 `alt/opt` 块在 whiteboard-cli 里会被画成错位的框（实测），时序图**不要用 alt**，把失败分支画成虚线箭头 + 注记。

## 2. 标准流水线（四步）

```bash
# ① 生成 DSL（推荐写成 .gen.cjs，坐标可算、可复现；不要手写几百行 JSON）
node app-arch.gen.cjs diagram.json

# ② 本地渲染自查（这一步不能省）
bash scripts/render.sh diagram.json diagram.png     # 或 .mmd
#   → 用 read_image 打开 diagram.png，检查溢出/重叠/对齐/连线

# ③ 拿到画板 token（二选一）
bash scripts/new-board.sh "<文档URL或doc_id>"       # 在文档末尾插一块空白画板并打印 token
#   已有画板：从 docs +fetch 的 <whiteboard token="…"> 里取

# ④ 写入画板（覆盖）
bash scripts/publish.sh <board_token> diagram.json
```

写入后拉一次核对图，别只信本地渲染：

```bash
lark-cli whiteboard +export --whiteboard-token <token> \
  --output-type preview --output ./check.jpg --as user    # 注意：preview 只出 jpg
```

## 3. 画应用架构图：三条硬规则

1. **横带 = 层**（接入 / 应用 / 支撑 / 数据），卡片 = 模块，**一条横带只表达一种东西**。
2. **连线只画必要的**：层间用「汇总箭头 + 标签」，不要每个模块连每个模块（15 条以上就成蜘蛛网）。决策类依赖用虚线。
3. **支撑域放右侧竖列**，不要塞进横带序列——否则跨层箭头必然穿过它。

完整模板（含生成器）见 [`examples/app-arch.gen.cjs`](examples/app-arch.gen.cjs)，产物见 `examples/app-arch.png`。

## 4. 交付前自查（缺一不可）

- [ ] 文字不溢出、不断词成单字（中文按 1em 估宽，卡片留 24px inset）
- [ ] 卡片同宽、同层同高、阶段/列严格对齐（用脚本算坐标，不靠肉眼）
- [ ] 连线全部正交（`lineShape: "rightAngle"`），不穿卡片
- [ ] 画布比例符合用途（贴 PPT 用 16:9：逻辑画布 1920×1080，渲染 2x）
- [ ] 客户可读的图：无实现术语（acl_version / payload / must_not / 幂等键），无编造的系统名
- [ ] 写板返回 `ok: true` 后再导预览图核对一次

## 5. 坑（详见 [`references/pitfalls.md`](references/pitfalls.md)）

| 坑 | 现象 | 处置 |
|---|---|---|
| 写板不带 `--overwrite` | 新内容叠加在旧内容上 | 重写一律加 `--overwrite` + 幂等 token |
| 幂等 token 每次重生成 | 重试写两遍 | token 由「内容 hash」派生，重试复用 |
| export 预览扩展名 | `file_precondition` 报错 | preview 只返 **jpg**，`--output` 用 `.jpg` |
| `--source @绝对路径` | `unsafe file path` | 路径只用 cwd 相对路径，或 `--source -` 走 stdin |
| `block_replace` 后沿用旧 block id | 后续编辑无变化 | 每次写后重新 fetch 拿新 id |
| DSL 里 `waypoints` | 转 OpenAPI 后退化成悬空竖线 | 改用 `fromAnchor/toAnchor` 让引擎绕 |
| 引用无外观的 frame 作为连线端点 | connector 悬空 | 给该 frame 至少加 `fillColor` |

## 6. 参考

- [`references/dsl-cheatsheet.md`](references/dsl-cheatsheet.md) — 节点、布局、连线、尺寸的速查（含 insets 与 fit-content 规则）
- [`references/app-arch-recipe.md`](references/app-arch-recipe.md) — 应用架构图/泳道图的坐标数学与排版配方
- [`references/pitfalls.md`](references/pitfalls.md) — 逐条实测坑与证据
- [`scripts/`](scripts/) — `render.sh` / `publish.sh` / `new-board.sh`
- [`examples/`](examples/) — 可跑的分层架构图生成器与产物
