# KanbanAgentSDK

这是一个可独立复制的 Swift Package。把整个 `AgentSDK` 目录复制到其他位置，即可通过 Swift Package Manager 引入；包内没有指向看板娘应用目录的源码路径。

支持 macOS 15+ 与 iOS 18+。提供 Agent 运行器、工具、Provider、会话、审批、Guardrail、Handoff、MCP 协议和追踪。看板娘的桌面控制、UI、Keychain 和业务工具不属于本包。

在另一个 Swift Package 中添加本地依赖：

```swift
dependencies: [.package(path: "/path/to/AgentSDK")],
targets: [
    .target(
        name: "YourApp",
        dependencies: [.product(name: "KanbanAgentSDK", package: "AgentSDK")]
    )
]
```

然后在 Swift 文件中 `import KanbanAgentSDK`。最小用法：

```swift
import Foundation
import KanbanAgentSDK

struct MyContext: Sendable {}

let provider = OpenAIResponsesProvider(
    configuration: AgentProviderConfiguration(
        id: "openai",
        endpoint: URL(string: "https://api.openai.com/v1/responses")!,
        model: "YOUR_MODEL_ID",
        apiKey: ProcessInfo.processInfo.environment["OPENAI_API_KEY"]
    )
)
let agent = AgentDefinition<MyContext, String>(
    id: "assistant",
    name: "Assistant",
    instructions: .fixed("You are a helpful assistant.")
)
let run = AgentRunner(provider: provider).run(
    agent: agent,
    input: AgentInput("Hello"),
    context: MyContext(),
    session: MemoryAgentSession()
)
let result = try await run.result.value
print(result.finalOutput ?? "")
```

自定义工具可实现 `AgentTool` 并用 `AnyAgentTool` 注册；自定义模型可实现 `AgentModelProvider`。`run.events` 提供运行事件。遇到审批时，从 `result.interruptions` 取得请求、用 `result.resumableState` 保存状态，再用 `AgentRunner.resume` 和以请求 ID 为键的决定恢复。

## 按需加载工具

在 `AgentDefinition` 的 `toolNamespaces` 中按名称分组已注册的工具。例如，将 `list_orders` 和 `get_order` 放入同一个工具组：

```swift
ToolNamespace(
    name: "orders",
    description: "查询订单列表、详情和配送状态。",
    toolNames: ["list_orders", "get_order"]
)
```

未分组的工具从首轮起即可调用。宿主显式选中的工具可以通过 `AgentInput.initiallyAvailableToolNames` 在本次运行中立即提供。

- 官方 OpenAI Responses 上支持 Tool Search 的模型使用托管搜索。HTTP 请求声明候选工具，模型按需加载 schema。已确认支持该功能的代理 endpoint 可在初始化 `OpenAIResponsesProvider` 时传入 `hostedToolSearch: true`。如果服务明确拒绝 `tool_search`，SDK 会在同一模型回合改用本地发现，并在当前运行中沿用该方式。
- 其他 Provider 使用普通函数 `discover_tools`。例如，`{"namespaces":["orders","shipping"]}` 会让 SDK 在下一模型回合发送这两个组的完整定义，范围限于当前运行。

### 比较全量加载和按需加载

SDK 调用方可用 `RunConfiguration(toolDiscoveryEnabled: false)` 运行全量加载基线。每次模型请求尝试都会发出 `modelRequestMeasured` 事件，包含加载方式、请求体大小、用量和耗时。Provider 缺少请求体大小或缓存计数时，对应指标为空。

看板娘对话栏的「缓存命中」悬浮提示按 Provider、模型和加载方式显示统计。成功完成的运行计入请求次数、请求体大小、未缓存输入 token 和最近 100 轮的 P95。等待用户审批的时间从耗时中扣除。

对照时用同一 Provider、同一模型和相同提示词，分别在新对话中测试纯聊天、单工具和跨工具组三类任务。偏好设置值 `true` 启用全量加载，`false` 恢复按需加载。

```sh
defaults write com.zhihaojiang.kanbanmusume agent.useEagerToolDefinitions -bool true
defaults write com.zhihaojiang.kanbanmusume agent.useEagerToolDefinitions -bool false
```

在此目录运行 `swift test` 验证独立包。
配置官方 OpenAI API 密钥后，可用 `KANBAN_LIVE_TOOL_SEARCH_TEST=1 swift test --filter testLiveResponsesToolSearchReadOnly` 验证真实接口。测试只读取随机生成的本地夹具，可通过 `KANBAN_LIVE_TOOL_SEARCH_MODEL` 指定模型。
