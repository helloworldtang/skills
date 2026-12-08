# 实测坑（每一条都踩过）

## 环境与认证

### 1. 沙箱里跑 lark-cli 报 `keychain Set failed`
**现象**：`[WARN] uat-client: token storage is not writable` + `error.type=storage`。
**原因**：token 缓存在 `~/Library/Application Support/lark-cli/`，文件沙箱只读。
**处置**：离开沙箱运行（放开文件权限），或先在该环境下跑一次 `lark-cli auth login`。

### 2. 身份不显式，读到的是 bot 视角
**现象**：`docs +fetch` 返回空或资源看不到。
**处置**：所有画板/文档命令加 `--as user`。

## 写入画板

### 3. 不带 `--overwrite` 会叠加
**现象**：改图后画板里新旧两版叠在一起。
**原因**：`+update` 默认 append。
**处置**：重写一律 `--overwrite`；只有"在既有图上加东西"才用 append。

### 4. 幂等 token 每次重新生成 → 重试写两遍
**现象**：网络抖动重试后节点翻倍。
**原因**：`--idempotent-token` 被当成"每次调用唯一"。
**处置**：token 从**内容 hash** 派生（`shasum -a 256 file | cut -c1-12`），同一次逻辑写入的重试必须复用同一个值。`scripts/publish.sh` 已内置。

### 5. `+export` 拿到的可能是缓存图
**现象**：写完画板导出预览，字节数和上一版完全相同，以为没写进去。
**原因**：preview 接口命中缓存。
**处置**：用 `--output-type raw`（看节点属性）或 `--output-type svg`（重新生成）交叉验证；飞书页面刷新后也能看到。

### 6. `--output ./x.png` 报 `failed_precondition`
**现象**：`preview response is .jpg but output path has extension .png`。
**处置**：preview 只返 jpg，用 `.jpg` 作扩展名。

### 7. `--source @/abs/path/file.json` 报 `unsafe file path`
**现象**：绝对路径被拒。
**处置**：只用 cwd 相对路径，或 `--source -` 走 stdin（推荐，避开转义问题）。

## 文档侧

### 8. 插画板拿不到 token
**现象**：`docs +update` 返回 `ok: true` 但找不到 token。
**处置**：响应结构不稳定，**递归搜** `block_type == "whiteboard"` 的 `block_token`；`scripts/new-board.sh` 已这么做。

### 9. `block_replace` 之后旧 block id 失效
**现象**：紧接着的 `block_insert_after --block-id <旧id>` 报 `Instruction produced no document changes`（或静默不生效）。
**原因**：替换后 block id 会变。
**处置**：每次写操作后重新 `docs +fetch --detail with-ids` 取最新 id，不要复用上一轮的。

### 10. XML 里的 `<` 被转义成 `&lt;`
**现象**：文档里显示字面量 `public &lt; internal`。
**处置**：正文里避免裸 `<`，用箭头 `→` 或 `由低到高：…` 表述。

### 11. 一次性插入含表格的大段内容失败但 ok=true
**现象**：`new_blocks` 返回 0，实际没插进去。
**处置**：分块写（标题/段落/表格分批），每次写完 fetch 验证。

## DSL 侧

### 12. connector 放进 `children` 就消失
**原因**：schema 规定 connector 只能在顶层 `nodes`。
**处置**：所有连线写进 `doc.nodes` 数组，不嵌进 frame。

### 13. 连线端点 frame 被优化掉 → 连线悬空
**现象**：连到某个 frame 的线不见了。
**原因**：没有 `fillColor/borderColor/borderWidth` 的 frame 会被当纯布局容器跳过。
**处置**：给被连接的 frame 至少加一个外观属性。

### 14. `waypoints` 转 OpenAPI 后失效
**现象**：本地预览正常（折线绕开了），写进画板变成一条悬空竖线。
**原因**：`--to openapi` 不支持自定义途经点，路径由 `fromAnchor/toAnchor` 重算。
**处置**：别用 `waypoints`；用锚点让引擎自己绕（右侧出线 → 列缝下行 → 目标卡顶）。

### 15. 卡片不等高 / 挤在一起
**原因**：`alignItems` 默认 `start`（不是 CSS 的 stretch），`gap`/`padding` 不写就是 0。
**处置**：显式写 `alignItems: "stretch"`、`gap`、`padding`。

### 16. 文字溢出到卡片外
**原因**：中文按 1em 算宽，且 shape 有 **12px 强制内边距**（cylinder 顶 32/底 10）。
**处置**：卡片宽 ≈ `字数 × 字号 + 24`；用 `whiteboard-cli --check` 验 `textOverflow=0`。

### 17. mermaid 时序图的 `alt` 块错位
**现象**：alt 框画在左侧、箭头跨栏，读不出来。
**处置**：时序图不用 `alt/opt`；失败分支画成虚线箭头 + 文字注记，或在图底加一条说明。

## 尺寸

### 18. 导出图不是 16:9
**原因**：渲染器在内容外**固定加 24px 外边距**。
**处置**：按 `1920-48 × 1080-48 = 1872×1032` 规划内容框；凑比例靠加宽列/压扁泳道，不靠留白。
