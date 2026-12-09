---
name: minigame-code-style
description: 微信小游戏生产级代码规范与架构约束，基于业界主流 ESLint(~25K⭐)+Prettier(~50K⭐) 栈的纯 JS/CommonJS 裁剪版。Use when writing or reviewing WeChat minigame JavaScript, 配置小游戏 ESLint、新增游戏模块（组合注入）、搭建新的小游戏项目、或为小游戏团队建立代码规范。
---

# 微信小游戏生产级代码规范

小游戏运行时是纯 JavaScript + CommonJS、无 npm、无构建链、无 TS 的封闭环境（`wx.*` 全局 API + Canvas 2D）。本 skill 把业界主流工具链按此环境裁剪，并把经过验证的小游戏架构约束固化下来，注入 AI 后生成即合规。

## 基准工具链

| 工具 | 角色 | 说明 |
|---|---|---|
| **ESLint 10**（flat config `eslint.config.mjs`） | 静态检查 | 主流标准（~25K⭐）；本地 devDependencies + `@eslint/js` recommended |
| **Prettier 3** | 格式化（可选） | ~50K⭐；小游戏项目通常不跑 Prettier，格式基线见「代码风格」，需要时用与之匹配的 `.prettierrc` |
| ~~typescript-eslint~~ | 裁掉 | 小游戏无 TS、无构建步骤，不引入 |

原则：**运行时零依赖零构建**（游戏包里只有源码），**开发期 lint 走项目 devDependencies**（`node_modules` 已 gitignore，且不进小游戏包）。ESLint 管逻辑与约定，代码风格按项目既有基线保持一致。

## Quick Start（新项目接入，拷贝即用）

四件套：`.npmrc` + `package.json` + `eslint.config.mjs` + `project.config.json` 的 packOptions。

### 1. `.npmrc`（公司内网 npm 源时必须）

```
registry=https://registry.npmjs.org/
```

全局 `.npmrc` 指向公司内网 Nexus 时个人项目装不下包；项目级 `.npmrc` 固定公共源，效果等同 nrm 切源且不影响全局工作配置。

### 2. `package.json`

```json
{
  "name": "<项目名>",
  "version": "1.0.0",
  "private": true,
  "description": "仅供开发期 lint 工具链使用，不参与运行时打包",
  "scripts": {
    "lint": "eslint game.js js openDataContext",
    "lint:fix": "eslint game.js js openDataContext --fix"
  },
  "devDependencies": {
    "@eslint/js": "^10.0.1",
    "eslint": "^10.9.1"
  }
}
```

然后 `npm install && npm run lint`。

### 3. `eslint.config.mjs`（放在项目根）

```js
// ESLint flat config —— 微信小游戏（纯 JS / CommonJS / wx 全局）
// 手动运行：npm run lint
import js from '@eslint/js'

export default [
  { ignores: ['audio_output/**', 'node_modules/**'] },
  js.configs.recommended,
  {
    languageOptions: {
      ecmaVersion: 2023,
      sourceType: 'commonjs',
      globals: {
        wx: 'readonly',
        GameGlobal: 'readonly',
        console: 'readonly',
        requestAnimationFrame: 'readonly',
        cancelAnimationFrame: 'readonly',
        setTimeout: 'readonly',
        clearTimeout: 'readonly',
        setInterval: 'readonly',
        clearInterval: 'readonly',
        performance: 'readonly',
      },
    },
    rules: {
      // caughtErrors none：catch(e){} 静默降级是既定风格，e 不要求使用
      'no-unused-vars': ['warn', { argsIgnorePattern: '^_', varsIgnorePattern: '^_', caughtErrors: 'none' }],
      'no-empty': ['error', { allowEmptyCatch: true }], // 空 catch 是既定降级风格：静默降级不中断主流程
      'no-useless-assignment': 'warn', // 存量待清理时先 warn 不挡 lint
    },
  },
]
```

要点：

- **`sourceType: 'commonjs'`** —— 小游戏模块是 `require`/`module.exports`，`import` 语法会直接报错。
- **globals 手写**，不引入 `globals` 包 —— 按项目实际用到的宿主全局增删（`console` 别漏，小游戏有它；开放数据域里可能还有 `sharedCanvas`）。
- **`allowEmptyCatch: true` + `caughtErrors: 'none'`** —— `wx.*` 失败静默降级是架构约定，空 catch 与未用的 `e` 合法。
- 存量代码有无用赋值/未用变量时先降 `warn`，新增代码要求清零。

### 4. `project.config.json` → `packOptions.ignore`

```json
"packOptions": {
  "ignore": [
    { "type": "file", "value": "eslint.config.mjs" },
    { "type": "file", "value": "package.json" },
    { "type": "file", "value": "package-lock.json" },
    { "type": "folder", "value": "node_modules" }
  ],
  "include": []
}
```

微信开发者工具会把根目录文件打进小游戏包（主包限 4MB），开发期文件全部显式排除。

### 踩坑记录（别再踩）

- **`npx --yes eslint@9` 直跑会挂**：flat config 里 `import '@eslint/js'` 按 ESM 规则从项目目录向上找 node_modules，npx 缓存在别处 → `ERR_MODULE_NOT_FOUND`。装成 devDependencies 即解。
- **`@eslint/js` 与 `eslint` 版本线不同步**：eslint@10.9.1 时 @eslint/js@10.9.1 不存在（是 10.0.1），分别查 latest 再写。
- **全局 npm 源是内网 Nexus**（公司机）时 `npx`/`npm install` 直接 ETIMEDOUT，项目级 `.npmrc` 切公共源。
- 想上 Prettier 时用匹配既有风格的配置：`{"semi": false, "singleQuote": true, "printWidth": 100, "tabWidth": 2, "trailingComma": "es5"}`，并对存量代码一次性 `--write`，避免长期双风格。

## 架构规范（Patterns）

### Pattern 1: 组合注入，单类宿主

主逻辑保持单入口单类（如 `game.js` 的 `class BubblePopGame`），每个能力是一个模块 `js/<name>.js`，导出 class 并走 `constructor(game)` 接收宿主引用，在宿主构造器里 `setupCanvas` 之前实例化并挂到 `this.<name>`。

```js
// js/ads.js
class Ads {
  constructor(game) {
    this.game = game          // 宿主引用，读 canvas/状态/存储
    this.rewardedAd = null
  }
}
module.exports = { Ads }

// game.js（构造器，setupCanvas 之前）
this.ads = new Ads(this)
```

模块只依赖宿主与 `wx.*` API；模块之间通过宿主中转（`this.game.share.xxx`），保持单向依赖、可独立摘除。读皮肤/主题等渲染前置数据的初始化注意与 `initBubbleCache` 的顺序。

### Pattern 2: 开放数据域隔离

`openDataContext/index.js` 是独立 JS 沙箱：只能用 `wx.getFriendCloudStorage` / `wx.getGroupCloudStorage` / `wx.getSharedCanvas` / `wx.onMessage`，不能用 `wx.cloud`/`wx.request`、不能 require 主域模块。好友/群昵称头像只有它能取到 —— 榜单行由它画到 sharedCanvas，主域整屏贴图（坐标 1:1，非榜单区保持透明）。主域与它通信只走 `postMessage`。主题 token 在域内持手工同步副本，主域改 token 时两侧同步改。

### Pattern 3: 后端与网络全降级

后端客户端所有方法 Promise 永不 reject，失败 `resolve(null)`；配置（URL/Key）为空时相关功能自动隐藏，其余功能照常。云端抖动、超时、断网都收敛到「功能不可见/不可用」，绝不影响游戏主流程。

### Pattern 4: `wx.*` 调用一律 try-catch

音效、震动、存储、分享等 `wx.*` API 调用逐处 try-catch 包裹，失败静默降级。异步回调走 `success`/`fail` 双分支，网络类再补超时兜底。

### Pattern 5: 资源池化与离屏缓存

- 音效：`InnerAudioContext` 走对象池（如 `popAudioPool`），循环里复用池内实例，启动音效懒加载、不并发预下载。
- 位图：按钮/气泡在离屏 canvas 预渲染并图集化（单张 1024×1024 分槽），改样式时同步改缓存逻辑与 `drawBubble` 的 fallback 分支。
- 一次创建、循环复用是默认写法；需要新实例时先看池和图集还有没有余量。

### Pattern 6: 判定收口

跨模式的条件判定收口到单一函数：限时模式统一 `isTimedMode()`（challenge + daily），结算文案、倒计时、加时逻辑都走它；新模式接入时只改这一处。同类判定（如广告日限的时区、分享奖励时间窗）同样保持单点定义。

### Pattern 7: 存储与配置集中

- 存储键统一项目前缀（如 `戳戳泡泡_`），新增键沿用前缀。
- 数值平衡参数集中在宿主 `this.balance`；难度递进等公式集中在独立方法（`getDifficultyLevel` 等）。
- 画布/坐标相关常量集中在 `setupCanvas`/`setupSafeArea` 一带，UI 缩放统一走 `this.S(px)`。

### Pattern 8: 渲染与帧率分场景

游戏内走 `requestAnimationFrame` 全帧率；菜单/静态页降帧（~30fps）省电；贴 sharedCanvas 的页面（排行榜/结算）保持渲染。自适应帧率逻辑集中在主循环 `gameLoop`。

### Pattern 9: 触摸与按钮命中区

交互走 `wx.onTouchStart/Move/End`。按钮在绘制时把命中区缓存到 `this.xxxBtn`，点击检测复用缓存，绘制与判定共用同一份数据。

## JS 代码风格

- **模块**：CommonJS —— `const { X } = require('./js/x')` / `module.exports = { X }`。
- **格式基线**（与存量代码一致）：无分号、单引号、2 空格缩进、多行对象/参数末尾带尾逗号。
- **命名**：模块文件小写英文单词（`backend.js`、`skins.js`）；类 `PascalCase`；方法/变量 `camelCase`；私有成员 `_camelCase`（`_lastSubmitAt`）；常量 `UPPER_SNAKE_CASE`（`BACKEND_URL`）；布尔用 `is/has/can` 前缀（`isTimedMode`、`available`）。
- **注释与文档用中文**，文件头注明模块职责与部署要点。
- **异步**：宿主 `wx.*` 回调包成 Promise 时在构造时 `resolve`（失败也 resolve），让上层始终 `await` 到值。

## Review Checklist

1. `npm run lint` 无 error；warning 相对上次不新增（存量清零或说明理由）。
2. 新能力走 `constructor(game)` 组合注入，`setupCanvas` 之前完成实例化。
3. 所有 `wx.*` 调用有 try-catch 或 `success/fail` 双分支；后端类方法失败返回 null。
4. 循环内无新建 `InnerAudioContext` / `wx.createCanvas`。
5. 限时/模式判定走收口函数，无散落的 `mode === 'xxx'` 字面量判定。
6. 新增存储键带项目前缀；数值进 `this.balance`。
7. 开放数据域改动只用了那 4 个 API，主域/域内职责没串。

## 新项目接入清单

1. 拷贝四件套：`.npmrc`、`package.json`、`eslint.config.mjs`、packOptions ignore。
2. `npm install && npm run lint`，按项目实际增删 globals 与 ignores。
3. 建目录骨架：`game.js`（宿主类）+ `js/`（能力模块）+ `openDataContext/`（榜单沙箱）。
4. 项目 CLAUDE.md 写明组合注入、降级、池化三条硬约束与 lint 命令。
