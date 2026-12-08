# DSL 速查（WBDocument v2）

画板 DSL 是 JSON，交给 `whiteboard-cli` 做布局与渲染。**能写什么**看这份，**怎么排**看 `app-arch-recipe.md`。

## 文档骨架

```json
{ "version": 2, "nodes": [ /* 顶层节点；connector 只能放这里 */ ] }
```

节点可以嵌套在 `frame.children` 里，**唯独 connector 不能嵌套**——嵌了会被静默丢弃。

## Frame（唯一能装子节点的类型）

```json
{
  "type": "frame", "id": "layers",
  "x": 32, "y": 160, "width": 1520, "height": 116,
  "layout": "none",              // horizontal | vertical | none | dagre
  "gap": 0, "padding": [0, 0, 0, 0],
  "justifyContent": "start", "alignItems": "stretch",
  "fillColor": "#F0F5FF", "borderColor": "#D6E4FF",
  "borderWidth": 1, "borderDash": "solid", "borderRadius": 14,
  "children": []
}
```

- `layout: "horizontal"` = flex-row，`fill-container` = flex:1，`fit-content` = auto；语义同 Flexbox。
- `layout: "none"` = **绝对定位**，子节点必须自带 `x/y`（本文示例的横带都用它，坐标由脚本算）。
- **`alignItems` 默认 `start`**（不是 CSS 的 stretch）：同排卡片要等高必须显式写 `alignItems: "stretch"`。
- `gap` / `padding` 建议永远显式写，不写会粘连/贴边。

> **虚拟 frame 陷阱**：没有 `fillColor` / `borderColor` / `borderWidth` 的 frame 在编译时可能被优化掉，子节点提升到父级；此时外部 connector 引用它会悬空。要当连线端点就给外观属性。

## Shape（rect / ellipse / cylinder / diamond / triangle / trapezoid）

```json
{
  "type": "rect", "id": "qa",
  "x": 152, "y": 53, "width": 230, "height": 64,
  "fillColor": "#FFFFFF", "borderColor": "#3AAE7B", "borderWidth": 2, "borderRadius": 10,
  "text": "问答会话",
  "fontSize": 16, "textColor": "#1F2329",
  "textAlign": "center", "verticalAlign": "middle"
}
```

- **强制内边距（TEXT_INSET）**：rect/ellipse/diamond/triangle 上下左右各 **12px**；cylinder 顶部弧形 32 + 底部 10。
  固定高度手算：`实际文字高 + 24`。例：14px 字号两行 ≈ 32px → `height ≥ 56`。
- `text` 里的换行用 `\n`；**不要**指望自动断行好看。
- `textAlign` / `verticalAlign` 的 shape 默认值是 `center` / `middle`（与 CSS 不同）。
- cylinder 禁止 `fill-container`，必须固定宽 + `fit-content`。

## Text（纯文本，用于标题、层标签、注记）

```json
{ "type": "text", "id": "title", "x": 32, "y": 40, "width": 1856, "height": 56,
  "text": "应用架构图（分层视图）", "fontSize": 30, "fontWeight": "bold",
  "textColor": "#1F2329", "textAlign": "center", "verticalAlign": "middle" }
```

层标签想「竖排居中」就用一个大高度 text + `verticalAlign: "middle"`，比旋转稳定。

## Connector（连线）

```json
{
  "type": "connector",
  "connector": {
    "from": "app-band", "to": "support-band",
    "fromAnchor": "right", "toAnchor": "left",
    "lineShape": "rightAngle",          // straight | polyline | curve | rightAngle
    "lineColor": "#B0B7C3", "lineWidth": 2,
    "lineStyle": "dashed",              // solid | dashed | dotted
    "endArrow": "arrow", "startArrow": "none",
    "label": "鉴权", "labelPosition": 0.5
  }
}
```

- `from` / `to` 可以是节点 id，也可以是 `{x, y}` 坐标。
- **只画必要的线**：层间用汇总箭头（接 `*-band` 的 id），别一个模块连一个模块。
- `waypoints` 只对 `polyline` 有意义；**转 OpenAPI 时会被吞掉**（实测退化成悬空竖线），绕线请靠 `fromAnchor/toAnchor` + 引擎自动绕。
- 线色统一 `#BBBFC4`，语义色只在强调时用（如失败/警示 `#D25D5A`，决策虚线 `#C98A1B`）。

## 尺寸与字号基线（16:9 画布）

| 项 | 值 |
|---|---|
| 逻辑画布 | **1920×1080**（渲染 `-s 2` → 3840×2160） |
| 外边距 | 32（画板本身还会再加 24，见 pitfalls） |
| 标题 / 副标题 | 30 / 15 |
| 层标签 | 20 bold |
| 卡片文字 | 15–16 |
| 注记 / 页脚说明 | 14–15 |
| 卡片高 | 单行 64，双行 76–88 |
| 横带 padding | 上下各 26 |

**中文宽度 ≈ 1em**，英文 ≈ 0.6em：卡片宽 ≈ `字数 × 字号 + 24×2`，宁宽勿窄。

## 配色（默认经典色板）

| 用途 | 取值 |
|---|---|
| 分层底色 | 主色 10–12% 提亮（见 `examples/app-arch.gen.cjs` 的 `tint()`） |
| 卡片 | 白底 + 主色 2px 描边 + 圆角 10 |
| 主色组 | 蓝 `#5B8FF9` · 绿 `#3AAE7B` · 紫 `#7B61D9` · 金 `#C98A1B` · 橙 `#C97B4A` |
| 正文 / 次要文字 | `#1F2329` / `#8A9099` |
| 连线 | `#BBBFC4` |

颜色只用来区分类别，别用来表达状态（状态用虚线 + 文案）。
