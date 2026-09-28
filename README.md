# 看板娘（macOS AI 桌面伙伴）

一个住在 Mac 桌面上、会陪伴用户，也能替用户动手做事的 AI 伙伴。你可以直接让它打开应用、查找电脑中的文件和执行受控操作；也可以把文件拖到角色身上，再用自然语言要求它分析数据、整理内容或完成其他处理。任务进行时，角色会通过动作和状态反馈展示当前进度；空闲时则保留桌宠的互动与情绪陪伴。

## 📋 目录

- [项目概述](#项目概述)
- [产品定位](#产品定位)
- [核心使用场景](#核心使用场景)
- [核心功能](#核心功能)
- [项目架构](#项目架构)
- [数据流动](#数据流动)
- [目录结构](#目录结构)
- [技术栈](#技术栈)
- [开发与运行](#开发与运行)
- [配置说明](#配置说明)

---

## 项目概述

Agent 核心现已作为自有 Swift Package `KanbanAgentSDK` 提供给其他项目使用；引入方式与示例见 [Swift Agent SDK](docs/Swift-Agent-SDK.md)。

看板娘是一个悬浮在桌面的 AI 伙伴应用。它以具有角色形象和情绪反馈的桌宠作为常驻入口，以能够理解自然语言、处理文件和操作电脑的 Agent 作为核心能力。陪伴与 Agent 并不是两套独立功能：角色让用户在工作时获得陪伴感，同时通过思考、工作、等待确认、成功和失败等动作，把 Agent 的运行状态自然地呈现出来。

主宠物窗口会按业务状态切换角色素材和状态提示，并在宠物附近按需显示输入、回复气泡、确认卡片与快捷菜单；完整对话和偏好设置继续使用独立窗口。

## 产品定位

> **会陪你，也会替你动手的 Mac 桌面伙伴。**

看板娘面向日常使用 Mac 处理文件、数据和应用操作的用户。用户不需要编写代码，也不需要理解 Shell、AppleScript、工具调用或 Agent 工作流，只需用自然语言说明想做什么。

产品的价值层级如下：

- **Agent 能力是核心功能价值**：真正帮助用户查找资料、处理文件、分析数据和操作电脑。
- **角色陪伴是产品形态与情绪价值**：在工作过程中保持存在感，并用动作表达任务状态。
- **自然语言是主要操作方式**：复杂能力应隐藏在简单指令之后，遵循“能力要高级，操作要普通”。
- **桌面常驻是主要入口**：用户无需切换到专门的开发工具或自动化平台即可发起任务。

看板娘不是以编程为主要场景的 Coding Agent，也不只是更换了角色外观的聊天机器人。Skills、命令、触发器和自动化等高级能力为日常任务服务，不应要求普通用户先理解或配置这些技术概念。

## 核心使用场景

1. **打开应用**：例如“帮我打开 Numbers”“打开 Safari”。
2. **查找本机文件**：例如“找一下我上周下载的销售报表”，并在候选结果中打开或定位文件。
3. **拖放后分析和处理**：把文件或目录拖到角色身上，再要求它总结、分类、转换、整理或生成结果。
4. **处理数据与文档**：读取表格、PDF、Word、图片等内容，分析数据并生成 XLSX、DOCX、PPTX 或 PDF。
5. **操作电脑完成任务**：优先使用稳定的结构化工具；没有专用工具时，通过 macOS Shortcuts、AppleScript、辅助功能以及后续的视觉 Computer Use 能力完成跨应用操作。

Computer Use 的长期目标是形成“观察当前界面 → 判断下一步 → 执行点击、输入、滚动或拖动 → 再次观察并验证结果”的闭环。涉及发送、删除、覆盖、安装或其他高风险操作时，必须先向用户展示清晰、易懂的确认信息。

应用使用 MVVM 分层。`PetStateCoordinator` 统一处理状态优先级、异步 run ID 和短暂效果，`PetViewBackend` 负责把对话、命令、自动化和触发器事件接入状态域；窗口尺寸、穿透、拖动和位置恢复由独立 AppKit 控制层处理。

### 主要特性

- 🎭 **多状态角色**：内置角色 + 自定义角色（最多 3 个），支持 GIF/APNG/PNG/JPEG、状态回退和多素材轮换
- 🧭 **状态驱动桌宠**：支持 idle、thinking、talking、working、waitingForConfirmation、success、error、sleeping 等 13 种状态
- 🖱️ **桌面级交互**：透明区域整窗穿透、Alpha 命中拖拽、位置恢复、动态窗口尺寸和屏幕边界约束
- 🤖 **AI 对话**：支持智谱清言、OpenAI-Compatible、Ollama（流式输出）
- 📎 **拖放文件任务**：把文件或目录拖到角色上，再输入分析、整理或处理指令
- 💬 **完整附件对话**：对话窗口支持文件选择、拖放、附件历史与图片多模态理解
- 🖥️ **桌面行动**：结构化打开应用、Spotlight 搜索、打开文件与 Finder 定位
- 🗂️ **原生结果卡片**：文件搜索结果可多选、打开、Finder 定位或再次加入输入
- 📄 **结构化文档**：读取和生成 XLSX、DOCX、PPTX 与 PDF（PPTX 写出使用 Keynote）
- 🧩 **macOS 应用自动化**：通过 Shortcuts、AppleScript 和辅助功能执行经确认的跨应用操作
- ↩️ **计划、差异与撤销**：变更前展示操作计划/文本差异，并可撤销最近的文件操作
- 🔐 **低打扰安全界面**：云端文件提示、目录授权状态和对话内工具日志可在偏好设置中独立开关，完整审计始终保留在设置页
- 🪟 **悬浮对话窗**：`Ctrl + T` 呼出独立无边框聊天窗口
- 🧠 **技能注入**：支持 Codex Agent Skill 标准目录（`SKILL.md` + 可选 `scripts/` 等资源），并兼容旧版单 `.md` 技能
- 📚 **外置 RAG 知识库**：可绑定多个任意目录，文档、分块和向量索引保存在所选目录内，支持 Agent 写入和带来源的知识问答
- 🛰️ **Codex 任务感知**：只读监听 Codex CLI / Desktop 本地 rollout，不干扰桌宠日常状态；任务完成后立即在输出框展示最终回复
- ⏱️ **自动化流程**：在偏好设置中创建常用提示词，按一次、15 分钟、小时、天、周、月、年等频率自动发送给模型
- 🧾 **命令执行管道**：模型可生成命令，客户端二次确认并执行安全命令
- 🧩 **结构化控制 API**：通过 `PetControlService` 提供 sendMessage、switchCharacter、runAutomation、updateSettings、importSkill 等稳定 Swift API
- 📝 **审计日志**：控制服务记录动作来源、请求 ID、执行状态和错误信息，便于追踪外部 Agent 行为
- 🎵 **音乐请求**：用户可配置 MP3 自定义工具，由 Agent 决定何时调用；其他音乐任务可由已导入的 Skill 指导
- 💾 **数据持久化**：普通配置使用 `@AppStorage + UserDefaults`，API Key 使用 macOS Keychain
- 🧰 **快捷入口**：右键快捷菜单、双击完整对话、Dock + 菜单栏入口
- ⏰ **自动交互**：随机间隔（270-330 秒）自动播放动作和消息

---

## 核心功能

### 1. 宠物交互
- 左键短按播放互动素材，拖动超过 4pt 时移动窗口且不触发点击
- 右键打开快捷菜单，双击打开完整对话
- 悬停显示输入框，AI 回复在限高气泡中流式展示
- 主气泡与完整对话窗口均可停止生成
- 透明像素和窗口空白区域不阻挡后方应用

### 2. 偏好设置
- **风格**：按桌宠绑定系统提示词、临时输入框提示语和随机主动消息，切换桌宠时自动切换
- **模型设置**：Provider、Model、API URL、API Key
- **布局**：休息阈值、气泡时长、命令确认方式和原布局参数
- **技能**：导入或生成 `agent.md`，新建/导入标准目录 Skill，并兼容旧版单 `.md` 技能
- **知识库**：添加、启停或移除外置知识库目录；移除引用不会删除目录内的 `.kanban-rag/index.json`
- **自动化**：新增、编辑、启停和删除自动化流程，设置名称、提示词和运行频率
- **角色绑定**：切换角色，导入 GIF/APNG/PNG/JPEG，并为每个业务状态配置多份素材与预览
- **关于**：应用信息与当前角色显示

### 3. 自动化流程
- 在偏好设置 → 自动化中创建常用提示词流程
- 支持仅运行一次、每15分钟、每小时、每天、每N天（2-7 天）、每周、每月、每年
- 可快速启用/停用或删除流程；空提示词不会进入调度
- 到期后自动把提示词发送给模型，并复用主宠物输出框显示结果
- 已运行的一次性流程会自动停用，重复流程会更新下次运行时间

### 4. 对话窗口
- `Ctrl + T` 打开悬浮对话窗口
- 支持多轮上下文，支持“新建对话”
- 使用原生 `tool_calls` 驱动 Agent 循环，而不是解析模型生成的命令文本
- 工具执行结果以 `tool message` 回灌模型，高风险操作需要用户确认
- 每轮注入当前本地日期、时间和时区

### 5. 通用 Agent Runtime

主窗口对话、设置页提示词自动化和 Ctrl+T 完整对话均由通用 Agent Runtime 编排，当前内置工具包括：

- `get_current_datetime`：读取本机日期、时间、星期和时区
- `list_knowledge_bases` / `search_knowledge_base`：列出并使用语义向量 + 关键词混合方式检索已启用的外置知识库
- `add_to_knowledge_base`：经用户确认后，将文本或 PDF、Office、RTF、图片 OCR 等本机文档分块并索引到指定知识库
- `list_directory` / `read_file`：目录和文本文件读取
- `read_document` / `get_file_info`：读取 PDF、Word、图片 OCR 等文档内容及元数据
- `search_files` / `open_file` / `reveal_in_finder`：Spotlight 搜索、打开文件和 Finder 定位
- `open_application`：按应用名称或 bundle identifier 启动 macOS 应用
- `write_text_file` / `copy_file` / `move_file`：经用户确认后写入、复制或移动文件
- `write_document`：结构化生成 PDF、DOCX、XLSX 或 PPTX
- `list_shortcuts` / `run_shortcut`：查看并运行 macOS 快捷指令
- `run_applescript` / `control_application`：经确认执行 AppleScript 或辅助功能操作
- `observe_desktop` / `perform_ui_action`：观察屏幕与 Accessibility 元素，维持跨观察的稳定窗口/元素身份和 AX 增量变化，理解表格、树、列表、滚动区域、WebView、焦点、选中、禁用与弹窗状态；AX 稀疏时自动用 OCR 补足，动作后再按预期状态自动验证
- 完整桌面动作：鼠标移动、悬停、按住/释放、精确拖拽、分段惯性滚动、特殊键/组合键、剪贴板文本与文件粘贴、菜单层级、打开/保存/目录面板和 Finder 跨应用文件拖放
- 自动恢复：验证失败时重新激活应用、执行强制 AX+OCR 观察并恢复按住的鼠标状态；仅对可证明幂等的设值、移动、悬停和释放动作自动重放一次
- `present_action_plan` / `undo_last_file_operation`：变更计划审批与最近文件操作撤销
- `run_command`：按用户配置的命令权限策略执行非交互式 Shell 命令
- `list_pet_characters` / `switch_pet_character`：桌宠角色查询与切换
- `list_automations` / `run_automation`：自动化查询与执行
- `list_configured_actions` / `run_configured_action`：查询并运行用户配置的动作模块
- `get_codex_task_status`：查询当前运行中的 Codex 任务、状态、工作目录和正在调用的工具

`AgentTool` 协议与 `AgentToolRegistry` 支持继续注册结构化工具。Runtime 支持多工具调用、结果回灌、未知工具/参数错误反馈、取消和人在回路确认。`APIManager` 读取当前模型配置并创建 AgentSDK Provider；Qwen/OpenAI-compatible、智谱和 Ollama 的请求构建与流式解析由 `AgentSDK/Sources/KanbanAgentSDK/Providers` 负责。

长会话接近上下文预算时，Runtime 会自动压缩较早轮次：保留稳定的系统提示和最近的完整用户轮次，将较早对话、工具调用与结果整理为结构化摘要。用户也可以通过 `/compact_context` 工具主动触发压缩；主动压缩不受自动阈值限制，会保留当前最新完整轮次并摘要更早内容。对使用业务空间专属域名的 OpenAI-Compatible/Qwen 配置，Runtime 会尝试查询模型元数据，并在估算上下文达到模型窗口的 85% 时触发；查询失败或未返回窗口大小时回退到 100,000 Token。压缩以完整轮次为边界，不会拆开 `tool_call`/`tool` 消息；摘要失败时保留原始历史并继续用户请求。界面仍保存完整可见对话，只有发给模型的 Agent 历史会被压缩，压缩请求也不会计入正常对话的缓存命中率。
- 与主窗口共用 `APIManager` 配置（同一套模型参数）

### 6. 命令执行（受控）
- 模型通过原生 `run_command` 工具请求执行命令，不解析回复文本中的命令标记
- 可在设置中选择宠物附近确认卡片或系统确认弹窗
- “命令权限”提供四种策略：任何命令都询问、仅风险命令询问、任何命令都允许、黑名单模式
- 风险模式仅自动放行明确的只读命令；写文件、联网、安装、进程与系统操作会请求确认
- 黑名单模式按不区分大小写的文本规则拒绝命令，其余命令直接执行
- 命令结果以结构化 `tool message` 回注给模型
- 本地自用版本不启用 App Sandbox，因此 Shell 子进程可以访问 Homebrew 等外部可执行文件

### 7. 音乐请求
- 用户配置的 MP3 动作作为自定义工具提供给 Agent，由 Agent 通过 `run_configured_action` 调用
- 不再按“我想听 / 播放 / 来一首”等关键词直接打开 Apple Music 搜索；可使用已导入的 Skill 指导 Agent 操作音乐 App

### 8. 机器可调用控制服务
- `PetControlService` 是应用内部唯一的稳定控制面
- 支持结构化请求/响应、错误码、请求来源、请求 ID 和 actor 标识
- 当前已覆盖消息发送、角色切换、自动化查询/更新/运行、设置更新和 skill 导入
- UI、未来的 AppIntents/Shortcuts、URL Scheme、localhost HTTP/WebSocket、MCP 都应作为适配层调用该服务

这么做的原因是避免外部大模型或 Agent 依赖 UI 文本、按钮层级、提示词格式或 shell 字符串来“猜”应用行为。稳定 Swift API 能让 OpenClaw 等外部控制方拿到明确的输入输出、错误码和审计记录，也能把权限确认、危险动作拦截和状态判断集中在一个地方维护。

---

## 项目架构

### MVVM 架构模式

```
┌─────────────┐      ┌──────────────┐      ┌─────────────┐      ┌─────────────┐
│    View     │─────▶│  ViewModel   │─────▶│   Service   │─────▶│ Model/Store │
│  (SwiftUI)  │◀─────│  (Backend)   │◀─────│  (Control)  │◀─────│   (Data)    │
└─────────────┘      └──────────────┘      └─────────────┘      └─────────────┘
      │                      │                      │                    │
      ▼                      ▼                      ▼                    ▼
  用户界面              界面状态              结构化动作            数据模型/存储
```

### 核心组件关系

```
PetApp (入口)
    │
    ├─▶ PetRootView (组件化主宠物视图)
    │       └─▶ PetViewBackend ─▶ PetStateCoordinator
    │               ├─▶ PetControlService
    │               ├─▶ AgentRuntime ─▶ AgentSDK Provider
    │               ├─▶ APIManager（配置与系统提示词）
    │               ├─▶ PetAssetResolver
    │               └─▶ TriggerDispatcher / AutomationStore
    │
    ├─▶ PetWindowController / PetWindowHitTestCoordinator
    │
    ├─▶ PreferencesView (设置窗口)
    │       └─▶ PreferencesViewBackend
    │               ├─▶ PetControlService
    │               ├─▶ AutomationStore
    │               ├─▶ 角色导入/删除
    │               ├─▶ staticMessages 持久化
    │               └─▶ agent/skill 文件管理
    │
    └─▶ DialogWindowController (Ctrl+T)
            └─▶ DialogChatView + DialogChatViewModel
                    └─▶ AgentRuntime ─▶ AgentSDK Provider
```

`PetControlService` 不替代 ViewModel 的界面状态职责，而是把“外部可控制的动作”从 UI 层抽出来。UI 触发、自动化触发和未来的跨进程 Agent 触发都应落到同一套服务方法上，避免同一动作在多个入口重复实现。

---

## 数据流动

### 1. 普通对话流程

```
用户输入
    │
    ▼
PetViewBackend.submitInput()
    │
    └─▶ AgentRuntime
             ├─▶ 原生 tool_calls
             ├─▶ run_configured_action → TriggerDispatcher → 动作模块
             ├─▶ 工具结果回灌
             └─▶ 继续推理直至最终回答
    │
    ▼
流式回调 onReceive
    │
    ▼
更新 streamedResponse
    │
    ▼
视图实时渲染
```

临时桌宠气泡和 Ctrl+T 完整对话共享同一套工具注册表与 Agent 循环。桌宠仅保留一个特殊会话，该会话会显示在 Ctrl+T 完整模式的历史列表中，可以在两种模式之间继续同一份聊天与工具调用上下文。在完整模式删除它会同时销毁桌宠上下文，下一次从桌宠发言时再创建新的唯一会话。桌宠会话默认在最后一次对话结束 30 分钟后销毁；可在偏好设置中将保留时长设为 5 分钟到 24 小时，或选择不销毁。设置页提示词自动化使用独立临时上下文，不会污染桌宠会话。

### 2. Agent/Skill 注入流程

```
systemPrompt
    │
    ├─▶ 读取 agent.md（可选）
    ├─▶ 读取已启用 Skill 的 name/description 目录（可选）
    ▼
APIManager.buildAugmentedSystemPrompt()
    ▼
合并后 system message 发送给模型
    │
    └─▶ 匹配 Skill 时调用 read_skill，读取对应 SKILL.md 与资源根目录
```

### 3. 命令执行闭环

```
模型返回原生 run_command tool_call
    │
    ▼
显示确认弹窗
    │
    ├─▶ 取消 ─▶ 回灌失败的 tool message
    └─▶ 执行 ─▶ runShell() 获取退出码和输出
                     │
                     ▼
                 结构化 tool message 回注消息历史
                     │
                     ▼
                 再次请求模型总结
```

### 4. 自动行为流程

```
onAppear / App 激活
    │
    ▼
startAutoActionLoop()
    │
    ▼
随机延迟 270-330 秒
    │
    ▼
performAutoAction()
    ├─▶ 播放动作 GIF
    └─▶ 优先展示 staticMessages，否则角色默认消息
```

### 5. 设置页自动化流程

```
偏好设置 → 自动化
    │
    ├─▶ 新增/编辑 AutomationFlow
    ├─▶ 设置提示词与 AutomationFrequency
    ├─▶ AutomationStore 持久化到 UserDefaults
    ▼
PetViewBackend 监听自动化变化
    │
    ├─▶ scheduleNextAutomationAction()
    ├─▶ 到期后筛选 dueAutomations()
    ├─▶ submitAutomation()
    ├─▶ 提示词任务进入 AgentRuntime
    │      ├─▶ 原生 tool_calls
    │      ├─▶ 高风险工具等待用户确认
    │      └─▶ 工具结果回灌后继续推理
    └─▶ markCompleted() 更新 lastRunAt / nextRunAt
```

自动化流程和随机自动行为是两套机制：随机自动行为只播放动作与静态提示；设置页的提示词自动化会按用户配置的频率创建一次独立 Agent 会话，并在主宠物输出框展示模型响应。绑定自定义工具的自动化直接通过 `TriggerDispatcher` 运行已保存的动作模块。

### 6. 结构化控制流程

```
UI / AppIntents / URL Scheme / localhost HTTP / MCP
    │
    ▼
PetControlService
    ├─▶ 校验结构化输入
    ├─▶ 检查忙碌状态与动作权限
    ├─▶ 调用 PetViewBackend / AutomationStore / UserDefaults
    ├─▶ 返回 DTO 或结构化错误码
    └─▶ 写入审计日志
```

该流程的目标是让外部 Agent 调用 `runAutomation(id:)`、`switchCharacter(index:)`、`importSkill(filePath:)` 这类明确动作，而不是通过模拟点击、读取 UI 文案、解析模型输出或拼接 shell 字符串来控制应用。

---

## 目录结构

```
看板娘/
├── README.md
├── LICENSE
├── 看板娘.xcodeproj/
├── 看板娘/
│   ├── Sources/
│   │   ├── App/
│   │   │   └── PetApp.swift
│   │   ├── Dialog/
│   │   │   ├── DialogWindowController.swift
│   │   │   ├── DialogChatView.swift
│   │   │   └── DialogChatViewModel.swift
│   │   ├── Models/
│   │   │   ├── PetVisualState.swift
│   │   │   ├── PetAnimationAsset.swift
│   │   │   ├── PreferencesData.swift
│   │   │   ├── PreferencesModels.swift
│   │   │   ├── AutomationModels.swift
│   │   │   ├── Provider.swift
│   │   │   └── LayoutConstants.swift
│   │   ├── Stores/
│   │   │   └── AutomationStore.swift
│   │   ├── ViewModels/
│   │   │   ├── PetViewBackend.swift
│   │   │   └── PreferencesViewBackend.swift
│   │   ├── Views/
│   │   │   ├── PetView.swift
│   │   │   ├── Pet/
│   │   │   │   └── NativeAnimatedImage.swift
│   │   │   └── Preferences/
│   │   │       ├── PreferencesView.swift
│   │   │       ├── Components/
│   │   │       └── PreferencesTabs/
│   │   ├── Services/
│   │   │   ├── APIManager.swift
│   │   │   ├── PetControlService.swift
│   │   │   ├── PetAssetResolver.swift
│   │   │   └── TriggerDispatcher.swift
│   │   ├── Window/
│   │   │   ├── PetWindowController.swift
│   │   │   └── PetWindowHitTestCoordinator.swift
│   │   ├── Utils/
│   │   │   └── gif_library.swift
│   │   └── UI/
│   │       ├── DesignSystem.swift
│   │       └── ViewModifiers.swift
│   └── Resources/
│       ├── Animations/
│       └── Assets.xcassets/
├── 看板娘Tests/
└── 看板娘UITests/
```

---

## 技术栈

### 核心框架
- **SwiftUI**：声明式 UI 与场景管理
- **AppKit**：窗口层级、无边框悬浮窗、系统事件监听
- **Combine**：定时器与响应式状态流

### 动画渲染
- **ImageIO / Core Animation**：系统原生 GIF/APNG 解码与透明动画渲染

### 数据与存储
- **UserDefaults**
- **@AppStorage**
- **macOS Keychain**（API Key）

### 网络通信
- **URLSession**
- **URLSessionDataDelegate**（SSE/流式解析）

---

## 开发与运行

### 环境要求
- macOS（工程部署目标为 **macOS 15.0**）
- 支持 macOS 15 SDK 的 Xcode

### 打开工程
1. 打开 `看板娘.xcodeproj`
2. 选择 Scheme：`看板娘`
3. 直接运行（`⌘R`）

### 命令行构建
```bash
xcodebuild -project 看板娘.xcodeproj -scheme 看板娘 -configuration Debug build
```

只运行单元测试并跳过 UI Tests Runner：

```bash
xcodebuild -project 看板娘.xcodeproj -scheme 看板娘 -destination 'platform=macOS,arch=arm64' -skip-testing:看板娘UITests -only-testing:看板娘Tests test
```

### 依赖说明
动画播放使用 macOS 系统框架，不需要第三方图片包。

---

## 配置说明

### 支持的 AI 服务商

#### 1. 智谱清言（zhipu）
```swift
provider: "zhipu"
apiUrl: "https://open.bigmodel.cn/api/paas/v4/chat/completions"
aiModel: "glm-4v-flash"
```

#### 2. OpenAI-Compatible（qwen）
```swift
provider: "qwen"
apiUrl: "https://dashscope.aliyuncs.com/compatible-mode/v1"
aiModel: "qwen-plus"
```

`qwen` 是历史保留的 provider ID，实际按 OpenAI-compatible `/v1/chat/completions` 流式接口发送和解析。可用于 DashScope、LM Studio、vLLM、LocalAI 等兼容服务；LM Studio 常用地址为 `http://localhost:1234/v1/chat/completions`。

偏好设置中可为每个服务保存独立的模型配置（名称、服务类型、模型、API 地址和 API Key），例如同时保留“通义千问云端”和“LM Studio 本地”，再将任意一项设为当前配置。API Key 按配置 ID 保存到 macOS Keychain，配置 JSON 不包含密钥。升级后首次启动会迁移旧版明文，仅在 Keychain 写入成功后删除 UserDefaults 旧值。

OpenAI-Compatible 配置只需填写 Base URL（例如 `https://example.com/v1`）；粘贴旧版完整的 `/chat/completions` 地址也会自动识别。发送对话时程序补全请求路径，模型设置则优先请求同服务的 `GET /models` 并提供下拉选择。阿里云百炼（包括业务空间专属域名）和 Ollama 在标准接口不可用时分别尝试原生模型列表接口；不支持列举模型的服务仍可手动填写模型 ID。

#### 3. Ollama（本地）
```swift
provider: "ollama"
apiUrl: "http://localhost:11434/api/chat"
aiModel: "qwen2.5"
apiKey: "ollama" // 本地模式通常不会校验
```

### 自定义角色存储路径

```text
~/Library/Application Support/{BundleID}/CustomAnimations/
```

### Agent/Skill 文件存储位置

```text
~/Library/Application Support/{BundleID}/AgentSkills/
```

新建或按目录导入的 Skill 会保留标准结构，例如 `weather/SKILL.md` 与
`weather/scripts/weather.sh`；旧版单 Markdown 技能仍可继续使用。

### 控制服务审计日志

```text
~/Library/Application Support/{BundleID}/AuditLogs/pet-control.jsonl
```

每一行是一条 JSON 事件，包含 action、requestID、source、actorID、status、message 和 createdAt。该日志用于追踪外部 Agent 或本地 UI 触发了哪些可控动作，以及动作是否成功。

### UserDefaults 键名

| 键名 | 类型 | 说明 |
|------|------|------|
| `aiModel` | String | 模型名称 |
| `systemPrompt` | String | 系统提示词 |
| `apiUrl` | String | API 地址 |
| `provider` | String | 服务商标识 |
| `overlapRatio` | Double | 布局重叠比例 |
| `petSleepMinutes` | Double | 空闲多久进入休息，0 表示关闭 |
| `petConversationRetentionMinutes` | Double | 桌宠对话上下文保留时长，5–1440 分钟，0 表示不销毁 |
| `commandConfirmationStyle` | String | `nearPet` 或 `systemAlert` |
| `bubbleAutoHideDuration` | Double | 回复气泡自动收起秒数 |

`apiKey` 仅作为旧版迁移键读取；迁移成功后会从 UserDefaults 删除，后续只保存在 macOS Keychain。
| `petWindowPlacement.v2` | Data | 显示器标识和相对窗口位置 |
| `selectedPetCharacterID` | String | 当前角色稳定 ID |
| `petConversationStyles.v1` | Data | 按角色 ID 保存的对话风格（系统提示词、输入框提示语、主动消息） |
| `staticMessages` | Data | 旧版全局静态提示词列表（JSON，兼容迁移） |
| `customCharacters` | Data | 自定义角色列表（JSON） |
| `agentFile` | Data | 已导入 agent 文件信息（JSON） |
| `skillFiles` | Data | 已导入 skill 文件列表（JSON） |
| `agentTemplateVersion` | Int | agent 模板版本号 |
| `automationFlows` | Data | 自动化流程列表（JSON） |

---

## 文件职责说明

### App 层
- **PetApp.swift**：应用入口、主窗体样式、偏好设置窗口管理、快捷键注册

### Dialog 层
- **DialogWindowController.swift**：可复用悬浮对话窗口控制器
- **DialogChatView.swift**：对话窗口 UI
- **DialogChatViewModel.swift**：多轮上下文与流式输出状态管理

### ViewModel 层
- **PetViewBackend.swift**：对话、命令、自动化和触发器到状态事件的业务接线
- **PetVisualState.swift**：状态、事件、优先级、run ID 防乱序和短暂效果回落
- **PetWindowController.swift**：动态尺寸、底部锚定、拖动位置和多显示器恢复
- **PreferencesViewBackend.swift**：设置分区管理、角色导入、agent/skill 管理

### Service 层
- **APIManager.swift**：读取模型配置、查询上下文窗口并增强 system prompt
- **PetControlService.swift**：机器可调用控制面，定义结构化请求/响应、错误码、动作路由和审计日志
- **GIFDurationCalculator.swift**：GIF/APNG 实际播放时长计算
- **PetAssetResolver.swift**：状态素材轮换、交互素材和统一回退链

### Store 层
- **AutomationStore.swift**：自动化流程的新增、更新、删除、启停、到期查询和 UserDefaults 持久化

### 动画与 Utils 层
- **NativeAnimatedImage.swift**：基于 ImageIO 的低缓存 GIF/APNG 播放
- **gif_library.swift**：内置角色库

---

## 开发建议

### 添加新角色
1. 准备待命素材（GIF、APNG、PNG 或 JPEG）以及可选互动素材
2. 在偏好设置 → 角色绑定导入，并确认拥有素材使用权
3. 点击“状态素材”为不同状态添加一份或多份素材；缺失状态会按统一回退链使用待命素材
4. 旧版 `normalGif/clickGif` 自定义角色按已确认策略不自动迁移，需要重新导入

### 添加新 AI 服务商
1. 在 `AgentSDK/Sources/KanbanAgentSDK/Providers` 实现请求构建和流式解析
2. 在 `APIManager.makeAgentModelProvider()` 接入新 Provider
3. 在模型配置和设置界面增加服务商选项及默认参数

### 扩展 skill 能力
1. 准备 `agent.md`（可导入或在设置页生成示例）
2. 准备包含 `name`、`description` frontmatter 的 `<skill-name>/SKILL.md`
3. 可在同一目录附带 `scripts/`、`references/`、`assets/` 等资源后整体导入
4. 也可以继续导入旧版单 `.md` 技能

### 接入外部 Agent
1. 优先把新能力补到 `PetControlService`，定义 Codable 请求、DTO 返回值和错误码
2. 再增加 AppIntents/Shortcuts、URL Scheme、localhost HTTP/WebSocket 或 MCP 适配器
3. 适配器只做鉴权、编解码和传输，不直接改 UI 状态或拼接 shell 命令
4. 高风险动作应在控制服务层集中做权限确认和审计，保证所有入口行为一致

这样可以保持“一个动作只有一个可信实现”。无论动作来自用户点击、快捷指令、OpenClaw 这类外部 Agent，还是未来的本地 HTTP/MCP 工具，最终都会走同一套校验、执行和日志路径。

---

## 许可证

本项目仅供学习和个人使用。

---

## 联系方式

如有问题或建议，欢迎提交 Issue。
