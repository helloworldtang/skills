# go-code-style

生产级 Go 代码风格、lint 与工程约束。基准：**gofmt/goimports（语言内置强制）+ Uber Go Style Guide（uber-go/guide，~29k⭐）**，工具统一走 **golangci-lint（~16k⭐，聚合 staticcheck/revive/gosec）**。适用于：编写/评审 Go 代码、新 Go 项目建立规范、golangci-lint 配置、重构既有 Go 代码。

## 0. 强制基座（先于一切风格讨论）

- 提交前必跑：`gofmt -l -w .`（或 `goimports -local <module前缀> -w .`）——格式与 import 分组无争议空间，不 review 格式问题
- `go vet ./...` 必须零输出
- CI/本地统一：`golangci-lint run`（配置见 §8），禁止各仓自选 lint 子集
- 注释语言跟随仓库既有约定（本项目系全部中文注释；导出符号必须有 doc comment，格式 `// FuncName 做什么。`）

## 1. 命名

- MixedCaps：`ParseAccount` / `httpClient`；缩写词保持惯用大写：`ID`、`URL`、`API`、`HTTP`、`DB`（不是 `Id`/`Url`/`Api`）
- 导出名 = 调用点可读：避免 `util.Helper`、`manager.Manager`；包名小写单词、不用复数/下划线、与目录同名
- 接口名：单方法接口用 `-er`（`Store`、`Validator`）；接口在**消费者侧**定义（小接口），生产者返回具体类型
- Getter 不加 `Get` 前缀（`user.Name()` 而非 `user.GetName()`）

## 2. 错误处理（Uber Guide 核心）

- 错误必须处理或有意忽略：`_ = f.Close()` 这种忽略**必须带注释说明为什么**
- 包装用 `%w` 并保留语义：`fmt.Errorf("装载策略: %w", err)`；判断用 `errors.Is` / `errors.As`，禁止字符串比较
- 业务错误定义 sentinel + 结构体两种：可判等的用 `var ErrXxx = errors.New(...)`；需携带字段的用 struct 实现 `Error()/Unwrap()`
- 错误消息全小写开头、不加标点、不带 "failed to" 前缀堆叠（包装层已表达上下文）
- **panic 只用于程序员错误**（不变量破坏、数组越界类）；可预期失败一律 error；库代码禁止 panic
- defer 里对错误的处理：写路径 `defer func() { _ = tx.Rollback(ctx) }()`（已提交时回滚为 no-op）是惯用法，带注释

## 3. context

- `ctx context.Context` 恒为第一个参数；请求级取消/超时/元数据全走 ctx
- 禁止把 ctx 存进结构体字段（例外：应用根对象/依赖容器持有一个可接受的根 ctx）；禁止传 nil ctx（用 `context.TODO()` 占位并 TODO）
- `context.WithTimeout` 必须立刻 `defer cancel()`；后台 goroutine 用 `context.Background()` + 自带超时，不继承请求 ctx 的生命周期
- 出站调用显式超时：http.Client{Timeout} 或 ctx deadline，二者至少其一

## 4. 并发

- 每个 goroutine 必须有明确退出路径（ctx.Done / channel / stopCh）；禁止裸 `go func()` 泄漏
- 共享状态：先想 channel，简单计数/缓存用 `sync.Mutex/RWMutex` + `atomic`；锁粒度最小化，RLock 优先
- 关闭 channel 永远由发送方执行；`sync.Once` 保护关闭动作
- 定时任务用 `time.NewTicker`（不用 `time.Tick` 泄漏）

## 5. 结构与接口

- 小接口消费者侧定义；"大而全的接口 + 到处 mock" 是反模式
- 依赖注入走构造函数参数（依赖容器 `Kernel` 模式可用，但组件自身不 import 容器——依赖用最小接口声明）
- 包循环零容忍：出现循环先想"这个类型该住哪"，用移动类型/接口下沉解，不用反射/全局变量绕
- 常量分组声明（`const (...)`），枚举带类型名：`type Status string; const (StatusActive Status = "active")`

## 6. 测试

- 表驱动为默认（`tests := []struct{ name string; ... }` + `t.Run(tt.name, ...)`）
- 断言用标准库 `errors.Is`/`!=` 判断；`t.Helper()` 修饰夹具；`t.Cleanup` 释放资源
- httptest 起假上游做契约测试（对 wire 字段断言，不对 mock 形状断言）
- 时间相关：注入 clock 或用短 TTL，禁止 sleep 依赖

## 7. 项目布局（本工作区惯例）

```
cmd/<svc>/main.go        入口：flag 解析 → logger → config.Load → app.New→Init→Run
internal/                业务代码（Go 强制外部不可 import）
  kernel/                依赖容器（可选，沿用 platform-service 惯例）
  handler/ service/ repository/   分层；handler 不写裸 SQL/bson
  pkg/                   横切工具（config/response/errors/...）
migrations/ 或 internal/migrations/   SQL 迁移（go:embed 自举优先）
```
- SDK/库放独立子目录模块（`sdk/go/` 带 `go.mod`）；消费方开发期用 `replace` 指本地，远端建好后删 replace
- 只提交必要文件：`config.yaml`、密钥、二进制一律 `.gitignore`

## 8. golangci-lint 配置模板（.golangci.yml）

```yaml
linters:
  disable-all: true
  enable:
    - errcheck      # 未检查的错误
    - govet         # go vet 超集
    - staticcheck   # 静态分析主力
    - revive        # 命名/惯用法（替代已废弃 golint）
    - gosec         # 安全（硬编码凭据/弱随机）
    - misspell
    - unconvert
    - unused
issues:
  exclude-rules:
    - path: _test\.go
      linters: [gosec]   # 测试里允许弱随机
```

## 9. 快速自检清单（review 前）

1. `gofmt -l .` 与 `go vet ./...` 干净？
2. 新增错误分支都 `errors.Is/As` 可判？被忽略的错误有注释？
3. 新 goroutine 的退出路径在哪一行？
4. ctx 是否首参、WithTimeout 是否 defer cancel？
5. 导出符号有中文 doc comment？包外可见面最小？
6. 表驱动覆盖了失败分支？测试断言的是 wire/行为而非实现形状？
