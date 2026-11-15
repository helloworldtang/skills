---
name: wechat-open-web-login
description: 给网站接入「微信开放平台网站应用登录」（PC 快捷登录+扫码，mp.weixin.qq.com 同款页内卡片形态）。当用户要给网站/认证服务加 PC 微信登录、排查 qrconnect 快捷登录不出现/授权后不回跳/扫码 state 过期/iframe 卡片问题时使用。含官方参数事实、基础设施前置、前端接棒病历与真机验收矩阵。不覆盖小程序登录（code2session）与公众号网页授权。
---

# 微信开放平台网站应用登录（PC 快捷登录）实施指南

目标形态（对标 mp.weixin.qq.com）：登录框内嵌微信卡片——PC 微信客户端在线时自动显示头像昵称+「微信快捷登录」两击登录；离线回落二维码扫码；全程不离开登录页。

## 0. 前置申请（一次性）

1. 微信开放平台（open.weixin.qq.com）企业认证（300 元/年）
2. 创建「网站应用」过审拿 AppID/AppSecret（类目：认证类站点选「商业服务>软件/建站/技术开发」；**类目搜索框只按二级类目名匹配**）
3. 应用详情配「授权回调域」= 认证服务域名（如 auth.example.com）
4. 客户端条件：微信 Win ≥3.9.11 / Mac ≥4.0.0（本地探测服务随客户端启动，`lsof -nP -iTCP -sTCP:LISTEN | grep WeChat` 可见 127.0.0.1:13013~13015/14013~14015）

## 1. 服务端（OAuth 授权码流 + 三个专属参数）

标准链路：`/connect/qrconnect` → 回调 `?code&state` → GET `sns/oauth2/access_token?appid&secret&code`（JSON，**openid/unionid 随 token 直接返回**）→ `sns/userinfo?access_token&openid`（昵称/头像，无 email；错误为 HTTP 200 + errcode/errmsg）。

**qrconnect URL 参数（缺一不可，顺序敏感）**：

| 参数 | 值 | 说明 |
|---|---|---|
| `stylelite=1` | 必须 | 新版 UI。**不传 = 旧版纯二维码 UI，永远没有快捷登录形态**（官方 FAQ 5；最易漏、最隐蔽） |
| `self_redirect` | 仅 iframe 传 `true` | iframe 内嵌：确认后 iframe 内自跳。**popup/顶层窗绝不带**（顶层带它确认后不跳转，卡死） |
| `fast_login=0` | 可选 | 强制纯二维码（「扫码登录」入口用）。**必须拼在 `#wechat_redirect` 之前**——fragment 之后的参数微信不读 |
| `#wechat_redirect` | 尾部 | 官方要求，缺失部分客户端不渲染 |

**iframe 探测机制（勿误判为浏览器权限问题）**：qrconnect 按 `window.top != window` 自动切紧凑模板，由**微信域 iframe 的 JS** 探测本机端口（CORS 只放行 open.weixin.qq.com）——iframe 本来就是正确形态，第三方顶层站点无需也不该自己做权限判定；iframe 加 `allow="local-network-access"`（Permissions-Policy 委托）保险。

**基础设施前置**：反向代理不能是 `X-Frame-Options: DENY`（拦死授权后 iframe 自跳，症状=裂图+接棒永不触发）——改 `SAMEORIGIN`（防跨站点击劫持等价保留）。

**state TTL ≥ 30 分钟**：微信二维码约 6 分钟过期，iframe 内「点击刷新」是 reload、**URL 里的 state 不变不重取**——用户超时刷新后再扫码，距 state 生成常超 10 分钟。state 失效时 302 到轻量中转页（`?error=1` 固定标记，不回显用户可控内容），防裸 JSON 渲染进登录框。

**userinfo 回填**：`sns/userinfo` 的 nickname/headimgurl 落库（JIT 建号写入 + 老用户 COALESCE 刷新，微信为权威源），经 userinfo 端点以 OIDC 标准 claim `nickname`/`picture` 暴露。

## 2. 前端（卡片 + 接棒）

```
登录框 = iframe 卡片（src=start?embed=iframe 返回的 URL，300×400 左右，
         allow="local-network-access"，stylelite 新 UI 自动适配头像/二维码）
       + 「扫码登录」文字链（fast_login=0 新开卡片/切换）
       + 绿色「微信快捷登录」按钮（popup 顶层窗降级：embed URL 拿不到时显示，
         window.open 打开、不带 self_redirect）
       + 邮箱/密码表单收为文字链回退（移动端/深链参数直达表单态）
```

**接棒链（授权后）**：iframe/popup 内自跳服务端 callback → 换 token → 302 轻量中转页 `?token&refresh_token&return_to` → 中转页 `postMessage({type, href})`（iframe→parent / popup→opener 后自关）→ 发起页监听 message 接棒。

**接棒病历（必守）**：
- 中转页**不能**落 SPA 的 oauth-callback 路由——iframe 内 SPA 自动跳转让父页失控
- 站内登录（无 return_to）接棒**必须走 App 级 handleLogin**（completeLogin + loadMenus + 落地），组件里自己 completeLogin 会导致登录成功但菜单树恒空 →「无权访问需 F5」（auth 项目 magic_link.vue 同款历史病历）
- 中转页类登录只带 token 对没有 user/permissions → handleLogin 内补一次 verify 填全会话
- 带 return_to（RP 授权上下文）→ completeLogin 统一收口整页回跳

## 3. 验收矩阵（真机，逐项过）

| 场景 | 操作 | 判据 |
|---|---|---|
| 在线快捷登录 | PC 微信在线 → 登录框直显头像昵称 → 点「微信快捷登录」→ 客户端「允许」 | 卡片内「登录中」→ 自动登录/回跳 RP，无 F5、无空菜单 |
| RP 端到端 | 从下游应用发起 OIDC 登录 | 登录后正确回跳下游，token/org_id 齐全 |
| 站内深链 | 直接开登录页登录 | 菜单齐全、用户名正常、无需刷新 |
| 离线回落 | 退出 PC 微信 | 出纯二维码（非空白、不卡「正在连接微信」） |
| 超时刷新 | 等二维码超时 → 点微信自带「点击刷新」→ 再扫码 | 登录成功或自动换码提示重扫，**不出现裸 JSON** |
| 扫码文字链 | 点「扫码登录」 | fast_login=0 纯码，全链同上 |
| popup 降级 | 破坏 embed 配置 | 绿按钮可见可点 → 弹窗扫码 → 接棒成功 |
| 注册 JIT | 新微信身份走注册页入口 | 自动建号不重复，带/不带 return_to 分流正确 |
| 表单切态 | ?invite= / ?mode=email / 移动视口 / 无 provider | 直达表单态、无空白页、切态双向可用 |

## 4. 排障速查（症状 → 根因）

| 症状 | 根因 |
|---|---|
| iframe 恒二维码，无头像昵称 | 缺 `stylelite=1`（最常见）；或微信客户端版本低/离线 |
| 授权确认后 iframe 裂图/白 | `X-Frame-Options: DENY` 拦回跳 → SAMEORIGIN |
| popup 确认后不跳转 | 顶层窗误带 `self_redirect=true` → 删 |
| 超时刷新后扫码报「无效 state」 | state TTL 太短（iframe reload 不换 state）→ ≥1800s |
| 扫码后登录框渲染裸 JSON | state 失效路径直回了 API 响应 → 失效也 302 中转页 |
| 登录成功但空菜单需 F5 | 接棒绕过 App.handleLogin（loadMenus 没跑）→ emit 上抛 |
| `?embed=1` 服务端 400 | serde `Option<bool>` 只认 true/false 字面量 → 改 `Option<String>` 宽容 1/true |

## 5. 方法论（本 skill 的元教训）

- **完成标准 = 用户真机走完业务闭环**（登录成功且落地页完好），环节验证只用于定位问题
- **归因顺序**：官方文档参数表 → 仓内同类先例（病历）→ 竞品实证（bigmodel/mp 行为）→ 实验推理；且实验结论先审实验环境（Playwright 自动 dismiss 原生权限弹窗、headless CLI 截图失真会制造假铁证）
- **反例出现时**默认"我的框架错了"，不是"它有特殊条件"
