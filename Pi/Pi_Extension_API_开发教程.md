# Pi Extension API 开发教程

> 面向第一次编写 Pi 扩展的开发者。目标是：先理解 Pi Extension
> 的工作方式，再学会注册工具、监听事件、注入消息、管理会话和接入外部服务。
>
> 文档依据：Pi 官方 Extensions
> 文档（`https://docs.pi.dev/latest/extensions`）。Pi 的 API
> 仍可能随版本变化，开发时请以你安装版本对应的官方文档和 TypeScript
> 类型定义为准。
>
> 更新时间：2026-12

------------------------------------------------------------------------

## 目录

1.  [先理解 Pi Extension 是什么](#1-先理解-pi-extension-是什么)
2.  [Extension、Agent、Session、Turn
    的关系](#2-extensionagent-sessionturn-的关系)
3.  [创建第一个 Extension](#3-创建第一个-extension)
4.  [Extension 放在哪里、如何加载](#4-extension-放在哪里如何加载)
5.  [两个最重要的对象：pi 和 ctx](#5-两个最重要的对象pi-和-ctx)
6.  [常用 ExtensionAPI 方法速查](#6-常用-extensionapi-方法速查)
7.  [事件系统 Events](#7-事件系统-events)
8.  [理解 Agent 生命周期](#8-理解-agent-生命周期)
9.  [消息注入：sendMessage 和
    sendUserMessage](#9-消息注入sendmessage-和-sendusermessage)
10. [注册自定义 Tool](#10-注册自定义-tool)
11. [注册命令、快捷键和 CLI 参数](#11-注册命令快捷键和-cli-参数)
12. [读取 Session 和保存扩展状态](#12-读取-session-和保存扩展状态)
13. [接入模型 Provider 和 MCP](#13-接入模型-provider-和-mcp)
14. [UI 扩展](#14-ui-扩展)
15. [实战：把外部任务交给 Pi Agent](#15-实战把外部任务交给-pi-agent)
16. [实战：监听 Agent 执行过程](#16-实战监听-agent-执行过程)
17. [开发时容易踩的坑](#17-开发时容易踩的坑)
18. [建议的学习路线](#18-建议的学习路线)
19. [API 快速索引](#19-api-快速索引)
20. [官方资料](#20-官方资料)

------------------------------------------------------------------------

# 1. 先理解 Pi Extension 是什么

Pi Extension 是一个运行在 **Pi 进程内部** 的 TypeScript 扩展模块。

它不是一个独立 HTTP 服务，也不是一个单独运行的 Agent。Pi
启动时加载扩展，并把一个 `pi` 对象传给扩展。扩展通过这个对象访问 Pi
提供的能力。

可以把它理解为：

-   Pi 是一台已经运行起来的 Agent 引擎。
-   Extension 是插入这台引擎的插件。
-   `pi` 是插件调用引擎功能的入口。
-   `ctx` 是当前事件、工具或命令的运行上下文。

一个 Extension 可以做很多事情：

  ---------------------------------------------------------------------------------------------------------
  能力                    用途                               主要 API
  ----------------------- ---------------------------------- ----------------------------------------------
  监听事件                知道 Agent                         `pi.on()`
                          什么时候开始、结束、调用工具       

  注册 Tool               给模型增加可以调用的工具           `pi.registerTool()`

  注入消息                从扩展向当前 Agent                 `pi.sendMessage()`
                          发送任务或上下文                   

  发送用户消息            像用户输入一样给 Agent 发消息      `pi.sendUserMessage()`

  注册命令                增加 `/hello` 这样的命令           `pi.registerCommand()`

  注册 Provider           接入自定义模型服务或模型网关       `pi.registerProvider()`

  管理工具                动态启用、禁用工具                 `pi.getActiveTools()`、`pi.setActiveTools()`

  管理 Session 数据       保存扩展自己的会话记录             `pi.appendEntry()`

  扩展 UI                 通知、确认框、状态栏、自定义渲染   `ctx.ui`、各种 renderer API

  运行外部命令            执行 git、docker 等命令            `pi.exec()`
  ---------------------------------------------------------------------------------------------------------

**最重要的边界：Extension API 是进程内 API。**

在另一个 Python/FastAPI 进程里，不能直接 import 并调用某个 Pi 实例的
`pi.sendMessage()`。外部程序需要通过 Pi RPC、SDK 或你自己编写的
HTTP/WebSocket 桥接服务来通信。

------------------------------------------------------------------------

# 2. Extension、Agent、Session、Turn 的关系

刚开始学习时，最容易混淆的是这几个概念。

## 2.1 Agent

Agent
是执行任务的主体。它接收消息、请求模型、调用工具，并根据工具结果继续推理。

## 2.2 Session

Session 是一次持续对话的记录，包含：

-   用户消息
-   Assistant 消息
-   Tool 调用和结果
-   模型切换记录
-   上下文压缩记录
-   扩展写入的自定义记录

一个 Session 可以有多个分支。

## 2.3 Turn

Turn 可以简单理解为一次模型响应及其工具调用过程。

例如：

1.  用户说："查看 Docker 容器状态。"
2.  模型请求 `docker_status` 工具。
3.  Pi 执行工具。
4.  工具返回结果。
5.  Pi 把结果交给模型。
6.  模型组织回答。

这通常属于同一个 Turn。

## 2.4 Agent Run

一次 Agent Run 可能包含多个 Turn。

例如模型调用工具后，还需要继续请求模型；如果又有排队消息、自动重试或上下文压缩重试，也可能继续产生后续运行。

因此：

-   `turn_end`：一个 Turn 结束。
-   `agent_end`：一次底层 Agent Run 结束。
-   `agent_settled`：Agent 已经完全空闲，不会再自动继续执行。

这三个概念不能混为一谈。

## 2.5 一个简单关系图

``` text
Pi Process
│
├── Extension A
├── Extension B
│
└── Agent Runtime
    │
    └── Session
        │
        ├── User Message
        ├── Agent Run
        │   ├── Turn 1
        │   │   ├── Model Request
        │   │   └── Tool Execution
        │   └── Turn 2
        │       └── Model Response
        │
        └── Session Entries
```

------------------------------------------------------------------------

# 3. 创建第一个 Extension

先创建一个最简单的扩展。

文件：`hello-extension.ts`

``` typescript
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
  // 监听 Session 启动
  pi.on("session_start", async (_event, ctx) => {
    ctx.ui.notify("Hello，Extension 已加载！", "info");
  });

  // 注册一个斜杠命令
  pi.registerCommand("hello", {
    description: "我的第一个 Pi 扩展命令",
    handler: async (args, ctx) => {
      ctx.ui.notify(`你好！参数：${args || "无"}`, "info");
    },
  });
}
```

运行：

``` bash
pi -e ./hello-extension.ts
```

启动后执行：

``` text
/hello
```

也可以传入参数：

``` text
/hello Pi
```

预期效果：Pi 显示一条通知。

## 3.1 Extension 的入口为什么是 default function？

``` typescript
export default function (pi: ExtensionAPI) {
  // 注册扩展功能
}
```

Pi 加载扩展时，会调用这个默认导出的函数，并把 `ExtensionAPI`
实例传进来。

你可以在这个函数里：

-   注册事件监听器
-   注册工具
-   注册命令
-   注册快捷键
-   注册模型 Provider
-   初始化扩展自己的配置

扩展工厂函数也可以是 `async`，Pi 会等待初始化完成后再继续启动。

------------------------------------------------------------------------

# 4. Extension 放在哪里、如何加载

## 4.1 全局扩展

放在：

``` text
~/.pi/agent/extensions/
```

例如：

``` text
~/.pi/agent/extensions/
├── hello.ts
├── docker.ts
└── monitor/
    └── index.ts
```

全局扩展对所有项目生效。

## 4.2 项目级扩展

放在当前项目：

``` text
项目目录/
└── .pi/
    └── extensions/
        └── docker.ts
```

项目级扩展只对当前项目生效，并且需要项目被 Pi 信任后才会加载。

## 4.3 临时加载

开发时可以直接指定：

``` bash
pi -e ./hello-extension.ts
```

也可以指定多个扩展：

``` bash
pi -e ./hello.ts -e ./docker.ts
```

## 4.4 热重载

自动发现目录中的扩展可以在 Pi 中执行：

``` text
/reload
```

重新加载扩展和相关资源。

## 4.5 多文件扩展

扩展复杂后，不建议把所有代码放在一个文件中：

``` text
~/.pi/agent/extensions/docker-manager/
├── package.json
├── index.ts
├── docker-client.ts
├── tools/
│   ├── list-containers.ts
│   └── start-container.ts
└── utils/
    └── logger.ts
```

`package.json` 可以声明入口：

``` json
{
  "name": "docker-manager",
  "dependencies": {
    "some-package": "^1.0.0"
  },
  "pi": {
    "extensions": ["./index.ts"]
  }
}
```

安装依赖：

``` bash
cd ~/.pi/agent/extensions/docker-manager
npm install
```

Pi 使用 jiti 加载 TypeScript 扩展，通常不需要自己先编译成 JavaScript。

------------------------------------------------------------------------

# 5. 两个最重要的对象：pi 和 ctx

Extension 的回调通常会收到两个对象：

``` typescript
pi.on("agent_start", async (event, ctx) => {
  // event：本次事件的数据
  // ctx：当前运行上下文
});
```

## 5.1 pi：扩展操作 Pi 的入口

`pi` 是 Extension API 对象。

它主要负责：

-   注册事件
-   注册 Tool
-   注册 Command
-   发送消息
-   管理模型
-   管理 Provider
-   管理工具启用状态
-   写入扩展 Session 记录

例如：

``` typescript
pi.sendUserMessage("检查 Docker 容器");
```

## 5.2 ctx：当前运行环境

`ctx` 是 Extension Context。

它主要负责提供当前环境信息和运行时操作：

  属性或方法                   作用
  ---------------------------- ------------------------------------------------
  `ctx.cwd`                    当前工作目录
  `ctx.mode`                   当前运行模式：`tui`、`rpc`、`json`、`print`
  `ctx.hasUI`                  当前是否支持 UI
  `ctx.ui`                     UI 通知、确认、输入、选择等
  `ctx.sessionManager`         读取当前 Session 数据
  `ctx.model`                  当前模型
  `ctx.modelRegistry`          模型注册表
  `ctx.thinkingLevel`          当前思考等级
  `ctx.scopedModels`           当前 Session 可用的模型范围
  `ctx.signal`                 当前 Agent Turn 的取消信号，可能为 `undefined`
  `ctx.isIdle()`               Agent 是否空闲
  `ctx.abort()`                请求取消当前 Agent 执行
  `ctx.hasPendingMessages()`   是否有等待处理的消息
  `ctx.shutdown()`             请求优雅关闭 Pi
  `ctx.getContextUsage()`      获取上下文使用量
  `ctx.compact()`              请求进行上下文压缩
  `ctx.getSystemPrompt()`      获取当前系统提示词

例如：

``` typescript
pi.on("agent_start", async (_event, ctx) => {
  console.log("工作目录：", ctx.cwd);
  console.log("当前模型：", ctx.model?.id);
  console.log("Session ID：", ctx.sessionManager.getSessionId());
  console.log("是否空闲：", ctx.isIdle());
});
```

## 5.3 不同回调中的 ctx 不完全一样

Pi 提供了不同的上下文类型：

  --------------------------------------------------------------------------------------
  上下文类型                  主要使用场景            额外能力
  --------------------------- ----------------------- ----------------------------------
  `ExtensionContext`          普通事件回调            基础上下文和 UI

  `ExtensionToolContext`      Tool 的 `execute()`     增加
                                                      `ctx.tools`、`ctx.executeTool()`

  `ExtensionCommandContext`   Command 的 `handler()`  增加 Session
                                                      创建、切换、等待空闲等能力
  --------------------------------------------------------------------------------------

例如 `ctx.waitForIdle()` 是 Command Context
提供的能力，不应该假设普通事件回调也能调用它。

------------------------------------------------------------------------

# 6. 常用 ExtensionAPI 方法速查

以下按用途分类。这里只列开发中最常见的方法，不代表完整 TypeScript
类型定义。

## 6.1 事件

  方法                      作用
  ------------------------- --------------------------------
  `pi.on(event, handler)`   监听 Pi 事件，返回取消监听函数

## 6.2 Tool

  -------------------------------------------------------------------------------------
  方法                                              作用
  ------------------------------------------------- -----------------------------------
  `pi.registerTool(definition)`                     注册自定义工具

  `pi.getAllTools()`                                获取所有工具的元数据

  `pi.getActiveTools()`                             获取当前启用的工具名称

  `pi.setActiveTools(names)`                        设置当前启用的工具

  `pi.registerToolRenderer(resolver)`               自定义工具调用的显示方式

  `pi.registerPendingNamespace(namespace, ready)`   声明正在加载的工具命名空间

  `pi.getPendingNamespaces()`                       获取等待加载的命名空间
  -------------------------------------------------------------------------------------

## 6.3 消息和 Session 记录

  -----------------------------------------------------------------------------
  方法                                      作用
  ----------------------------------------- -----------------------------------
  `pi.sendMessage(message, options?)`       注入扩展自定义消息

  `pi.sendUserMessage(content, options?)`   发送一条真正的用户消息

  `pi.appendEntry(customType, data?)`       保存扩展自定义 Session
                                            记录，不进入模型上下文

  `pi.appendUsage(record)`                  记录额外模型调用的 Token 用量

  `pi.setSessionName(name)`                 设置 Session 名称

  `pi.getSessionName()`                     获取 Session 名称

  `pi.setLabel(entryId, label)`             给 Session Entry 设置标签
  -----------------------------------------------------------------------------

## 6.4 Command 和交互

  方法                                       作用
  ------------------------------------------ -------------------------
  `pi.registerCommand(name, options)`        注册 `/command`
  `pi.getCommands()`                         获取当前可用命令
  `pi.registerShortcut(shortcut, options)`   注册键盘快捷键
  `pi.registerFlag(name, options)`           注册 CLI 参数
  `pi.getFlag(name)`                         读取扩展注册的 CLI 参数

## 6.5 UI 和渲染

  ------------------------------------------------------------------------------------
  方法                                             作用
  ------------------------------------------------ -----------------------------------
  `pi.registerMessageRenderer(type, renderer)`     自定义消息渲染

  `pi.registerEntryRenderer(type, renderer)`       自定义 Session Entry 渲染

  `pi.registerMarkdownTransformer(fn, options?)`   修改终端显示的 Markdown

  `ctx.ui.notify()`                                显示通知

  `ctx.ui.confirm()`                               显示确认框

  `ctx.ui.select()`                                显示选择框

  `ctx.ui.input()`                                 请求单行输入

  `ctx.ui.editor()`                                请求多行编辑

  `ctx.ui.setStatus()`                             设置状态栏

  `ctx.ui.setWidget()`                             设置编辑器附近的 Widget

  `ctx.ui.custom()`                                创建自定义 TUI 交互界面
  ------------------------------------------------------------------------------------

## 6.6 模型和 Provider

  方法                                        作用
  ------------------------------------------- -------------------------
  `pi.setModel(model)`                        切换当前 Session 的模型
  `pi.getThinkingLevel()`                     获取思考等级
  `pi.setThinkingLevel(level)`                修改思考等级
  `pi.registerProvider(name, config)`         注册或覆盖模型 Provider
  `pi.unregisterProvider(name)`               删除扩展注册的 Provider
  `pi.registerVirtualModel(model)`            注册虚拟模型
  `pi.unregisterVirtualModel(provider, id)`   删除虚拟模型

## 6.7 MCP 和其他能力

  方法                                   作用
  -------------------------------------- ----------------------------
  `pi.registerMcpServer(name, config)`   注册 MCP Server
  `pi.unregisterMcpServer(name)`         注销 MCP Server
  `pi.getMcpServers()`                   获取 MCP Server
  `pi.events.on(name, handler)`          监听扩展间自定义事件
  `pi.events.emit(name, data)`           发送扩展间自定义事件
  `pi.exec(command, args, options?)`     执行外部程序，不经过 Shell
  `pi.getSettings()`                     获取合并后的有效配置

### 注意：pi.exec 和 Bash 不一样

``` typescript
const result = await pi.exec("docker", ["ps", "-a"], {
  timeout: 10_000,
  cwd: process.cwd(),
});

console.log(result.stdout);
console.log(result.stderr);
console.log(result.code);
```

`pi.exec()` 直接执行程序和参数，不会自动经过 Shell。

如果需要 `&&`、管道、变量展开等 Shell 功能，需要明确调用对应
Shell，且要注意命令注入风险。

------------------------------------------------------------------------

# 7. 事件系统 Events

事件是 Extension 最重要的能力之一。

通过事件，扩展可以知道 Pi 内部发生了什么。

## 7.1 常见事件分类

### 启动和资源事件

  Event                  触发时机
  ---------------------- ---------------------------------------
  `project_trust`        Pi 判断是否信任当前项目时
  `resources_discover`   发现 Skills、Prompts、Themes 等资源时
  `mcp_servers_change`   扩展注册或注销 MCP Server 后

### Session 事件

  Event                      触发时机
  -------------------------- ----------------------------------
  `session_start`            Session 启动、加载或重新加载
  `session_info_changed`     Session 名称变化
  `session_before_switch`    创建新 Session 或切换 Session 前
  `session_before_fork`      Fork 或 Clone 前
  `session_shutdown`         当前 Session 运行环境关闭前
  `session_before_compact`   上下文压缩前
  `session_compact`          上下文压缩成功后
  `session_compact_failed`   上下文压缩失败
  `session_before_tree`      切换 Session 分支前
  `session_tree`             Session 分支切换后

### Agent 和 Turn 事件

  Event                   触发时机
  ----------------------- ------------------------------------------
  `before_agent_start`    Agent Run 启动前
  `agent_start`           Agent Run 开始
  `agent_end`             一次底层 Agent Run 结束
  `agent_before_settle`   Agent 即将完全空闲，可追加记录或请求继续
  `agent_settled`         Agent 完全空闲，不会自动继续
  `turn_start`            一个 Turn 开始
  `turn_end`              一个 Turn 结束

### Message 事件

  Event              触发时机
  ------------------ ------------------------
  `message_start`    一条消息开始
  `message_update`   Assistant 消息流式更新
  `message_end`      一条消息结束

注意：`message_start` 和 `message_end` 不只针对 Assistant，也可能针对
User、Tool Result、Custom Message。

### Tool 事件

  Event                     触发时机
  ------------------------- --------------------------------------------------
  `tool_execution_start`    工具执行生命周期开始
  `tool_call`               工具真正执行前，可以修改参数或阻止调用
  `tool_execution_update`   工具执行过程中产生进度
  `tool_result`             工具执行结果产生后、最终结束事件前，可以修改结果
  `tool_execution_end`      工具执行生命周期结束

### 模型和 Provider 事件

  -----------------------------------------------------------------------
  Event                               触发时机
  ----------------------------------- -----------------------------------
  `model_select`                      当前模型发生变化

  `thinking_level_select`             思考等级发生变化

  `context`                           每次模型请求前，修改不包含 System
                                      Message 的上下文消息

  `context_with_system`               每次模型请求前，修改包含 System
                                      Message 的完整消息

  `before_provider_headers`           Provider 请求 Header
                                      组装完成、发送前

  `before_provider_request`           Provider 请求 Payload
                                      构建完成、发送前

  `after_provider_response`           收到 Provider HTTP 响应时

  `provider_stream_event`             收到解析后的 Provider 流事件时

  `cache_warming_decision`            Pi 决定是否进行 Prompt Cache 预热时
  -----------------------------------------------------------------------

### 输入和 UI 事件

  Event               触发时机
  ------------------- ---------------------------------------
  `input`             用户输入进入 Agent 处理流程时
  `user_bash`         用户通过 `!` 或 `!!` 执行 Bash 命令时
  `ui_prompt_start`   扩展开始等待用户完成 UI 交互
  `ui_prompt_end`     UI 交互等待结束

## 7.2 如何监听事件

``` typescript
pi.on("agent_start", async (event, ctx) => {
  console.log("Agent 开始运行");
});

pi.on("agent_end", async (event, ctx) => {
  console.log("本次 Agent Run 结束");
});

pi.on("agent_settled", async (event, ctx) => {
  console.log("Agent 已经完全空闲");
});
```

## 7.3 事件处理器可以做什么？

事件处理器不只是接收通知。

大体有四种行为：

  类型   说明                       例子
  ------ -------------------------- ------------------------
  通知   只观察事件                 记录 `agent_start`
  修改   修改事件中的数据           修改 `tool_call.input`
  转换   返回新数据交给后续处理器   修改 `context`
  拦截   阻止原有操作               阻止危险 Tool Call

并不是所有事件都支持返回值。具体能否修改、拦截或取消，必须看对应事件的文档。

------------------------------------------------------------------------

# 8. 理解 Agent 生命周期

这部分建议重点掌握，因为开发任务管理、状态监控、语音委派都离不开它。

## 8.1 一次完整的 Agent 运行

``` text
用户输入
   │
   ▼
input
   │
   ▼
before_agent_start
   │
   ▼
agent_start
   │
   ▼
turn_start
   │
   ▼
模型请求
   │
   ├── message_start
   ├── message_update
   └── message_end
   │
   ▼
工具调用（如果有）
   │
   ├── tool_execution_start
   ├── tool_call
   ├── tool_execution_update
   ├── tool_result
   └── tool_execution_end
   │
   ▼
turn_end
   │
   ├── 还有工作？── 是 ──► 下一个 turn_start
   │
   ▼ 否
agent_end
   │
   ▼
agent_before_settle
   │
   ├── 要继续？── 是 ──► agent_start
   │
   ▼ 否
agent_settled
```

这是一张概念图。真实流程还可能包含重试、自动压缩、排队消息和取消等分支。

## 8.2 agent_end 和 agent_settled 的区别

这是最容易误用的地方。

### agent_end

表示一次底层 Agent Run 结束。

但 Pi 可能还会：

-   自动重试
-   自动压缩上下文后重试
-   处理已经排队的消息
-   继续后续工作

所以不能简单地把 `agent_end` 当成任务最终完成。

### agent_settled

表示 Agent 已经完全空闲。

如果你要在任务结束后：

-   更新任务状态为完成
-   通知外部 Task Manager
-   通知语音系统播报结果
-   释放任务级资源

通常应该优先考虑 `agent_settled`。

但如果你需要捕获每次底层 Run 的结束情况，则监听 `agent_end`。

## 8.3 message_end 和 agent_settled 的区别

-   `message_end`：一条消息结束。
-   `agent_settled`：整个 Agent 执行流程结束。

一条消息结束不代表 Agent 任务完成。

------------------------------------------------------------------------

# 9. 消息注入：sendMessage 和 sendUserMessage

这是实现外部任务委派时最重要的一组 API。

## 9.1 sendMessage：发送扩展自定义消息

``` typescript
pi.sendMessage(
  {
    customType: "external-task",
    content: "检查 Docker 容器 agent-user-001 是否正常运行",
    display: true,
    details: {
      taskId: "task-001",
      source: "voice",
    },
  },
  {
    triggerTurn: true,
    deliverAs: "steer",
  },
);
```

理解：

-   `customType`：自定义消息类型。
-   `content`：发给模型的内容。
-   `display`：是否在 TUI 中显示。
-   `details`：扩展自己的附加数据。
-   `triggerTurn`：Agent 空闲时是否立即触发模型请求。
-   `deliverAs`：Agent 正在运行时，消息如何排队。

自定义消息会参与模型上下文。

### deliverAs 有哪几种？

  ---------------------------------------------------------------------------------------------------
  值                      含义                                     适用场景
  ----------------------- ---------------------------------------- ----------------------------------
  `steer`                 在当前 Assistant Turn                    希望当前任务过程中调整方向
                          的工具执行完成后、下一次模型请求前送入   

  `followUp`              等 Agent 当前工作全部结束后再送入        当前任务完成后执行下一项任务

  `nextTurn`              留到下一次用户提示时再处理               只想暂存消息，不立即干预当前任务
  ---------------------------------------------------------------------------------------------------

`triggerTurn: true` 只对 `steer` 和 `followUp` 有效；对 `nextTurn`
无效。

## 9.2 sendUserMessage：发送真正的用户消息

``` typescript
pi.sendUserMessage("检查 Docker 容器 agent-user-001");
```

它相当于模拟用户输入一条消息。

如果 Agent 正在执行：

``` typescript
pi.sendUserMessage(
  "请特别检查容器的内存使用情况",
  {
    deliverAs: "steer",
  },
);
```

如果要排在当前任务之后：

``` typescript
pi.sendUserMessage(
  "任务完成后再生成一份总结",
  {
    deliverAs: "followUp",
  },
);
```

## 9.3 两者的区别

  对比                    `sendMessage()`              `sendUserMessage()`
  ----------------------- ---------------------------- --------------------------------------
  消息身份                扩展自定义消息               用户消息
  是否进入模型上下文      是                           是
  是否触发 Agent          通过选项控制                 空闲时默认触发
  是否经过 `input` 事件   否                           是
  是否能携带自定义类型    是                           不能按同一种 Custom Message 方式设置
  典型用途                扩展内部任务、上下文、状态   模拟用户提交任务

### 怎么选？

-   外部语音模型委派任务、扩展内部控制消息：考虑 `sendMessage()`。
-   希望消息表现得像用户亲自输入：考虑 `sendUserMessage()`。

如果需要扩展命令、Skill 命令或 Prompt Template
被解析，`sendUserMessage()` 可以使用：

``` typescript
pi.sendUserMessage("/review src/index.ts", {
  expandPromptTemplates: true,
});
```

默认情况下，`expandPromptTemplates` 是 `false`。

------------------------------------------------------------------------

# 10. 注册自定义 Tool

Tool 是给 LLM 调用的函数。

例如你想让 Pi 能够查询 Docker 容器状态，就可以注册一个 Docker Tool。

## 10.1 一个完整例子

文件：`docker-tool.ts`

``` typescript
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";

export default function (pi: ExtensionAPI) {
  pi.registerTool({
    name: "docker_status",
    label: "Docker 容器状态",
    description: "查询指定 Docker 容器的运行状态",

    parameters: Type.Object({
      container_name: Type.String({
        description: "Docker 容器名称",
      }),
    }),

    async execute(toolCallId, params, signal, onUpdate, ctx) {
      const response = await fetch(
        "http://127.0.0.1:8000/docker/status",
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            container_name: params.container_name,
          }),
          signal,
        },
      );

      if (!response.ok) {
        return {
          content: [
            {
              type: "text",
              text: `Docker API 请求失败：${response.status}`,
            },
          ],
          details: {},
          isError: true,
        };
      }

      const result = await response.json();

      return {
        content: [
          {
            type: "text",
            text: JSON.stringify(result, null, 2),
          },
        ],
        details: result,
      };
    },
  });
}
```

这里的关键是：

``` typescript
pi.registerTool({
  name: "docker_status",
  parameters: ...,
  async execute(...) {
    // 真正的工具逻辑
  },
});
```

## 10.2 Tool 的参数定义

Pi 使用 TypeBox 定义参数 Schema。

例如：

``` typescript
parameters: Type.Object({
  name: Type.String(),
  count: Type.Optional(Type.Number()),
  enabled: Type.Boolean(),
})
```

它相当于告诉模型：

``` json
{
  "name": "字符串",
  "count": "可选数字",
  "enabled": "布尔值"
}
```

Pi 会根据 Schema 校验模型传入的参数。

## 10.3 Tool 的执行参数

``` typescript
async execute(
  toolCallId,
  params,
  signal,
  onUpdate,
  ctx
) {
}
```

  参数           作用
  -------------- ------------------------
  `toolCallId`   本次工具调用 ID
  `params`       模型提供的参数
  `signal`       取消信号
  `onUpdate`     向 Pi 报告工具执行进度
  `ctx`          Tool 执行上下文

## 10.4 如何发送执行进度？

``` typescript
onUpdate?.({
  content: [
    {
      type: "text",
      text: "正在连接 Docker 宿主机...",
    },
  ],
  details: {
    status: "connecting",
  },
});
```

最后返回：

``` typescript
return {
  content: [
    {
      type: "text",
      text: "容器运行正常",
    },
  ],
  details: {
    status: "running",
  },
};
```

这样模型可以拿到最终工具结果，扩展也可以监听工具执行进度。

## 10.5 Tool 的错误处理

可以抛出异常：

``` typescript
throw new Error("Docker 服务连接失败");
```

也可以返回：

``` typescript
return {
  content: [
    {
      type: "text",
      text: "Docker 服务连接失败",
    },
  ],
  details: {},
  isError: true,
};
```

不要把 HTTP 500、连接超时等错误伪装成成功结果。

------------------------------------------------------------------------

# 11. 注册命令、快捷键和 CLI 参数

## 11.1 注册命令

``` typescript
pi.registerCommand("docker", {
  description: "检查 Docker 状态",

  handler: async (args, ctx) => {
    ctx.ui.notify(
      `正在检查：${args || "所有容器"}`,
      "info",
    );
  },
});
```

使用：

``` text
/docker
/docker agent-user-001
```

## 11.2 注册快捷键

``` typescript
pi.registerShortcut("ctrl+shift+d", {
  description: "显示 Docker 状态",
  handler: async (ctx) => {
    ctx.ui.notify("Docker 状态检查", "info");
  },
});
```

## 11.3 注册 CLI 参数

``` typescript
pi.registerFlag("debug-extension", {
  description: "开启扩展调试模式",
  type: "boolean",
  default: false,
});
```

读取：

``` typescript
pi.on("session_start", () => {
  if (pi.getFlag("debug-extension")) {
    console.log("扩展调试模式已开启");
  }
});
```

------------------------------------------------------------------------

# 12. 读取 Session 和保存扩展状态

## 12.1 读取 Session

``` typescript
pi.on("session_start", async (_event, ctx) => {
  const sessionId = ctx.sessionManager.getSessionId();
  const entries = ctx.sessionManager.getEntries();

  console.log("Session ID:", sessionId);
  console.log("Entry 数量:", entries.length);
});
```

常用方法：

  方法                      作用
  ------------------------- --------------------------
  `getSessionId()`          Session ID
  `getSessionFile()`        Session 文件
  `getSessionName()`        Session 名称
  `getEntries()`            获取所有 Entry
  `getBranch()`             获取当前活动分支
  `getTree()`               获取 Session 树
  `getLeafId()`             当前分支末尾 Entry ID
  `getLeafEntry()`          当前末尾 Entry
  `buildContextEntries()`   构建当前模型上下文 Entry

`sessionManager` 在 Extension Context
中主要提供只读访问。不要把它当成可以任意修改 Session 的数据库接口。

## 12.2 appendEntry：保存扩展自己的数据

``` typescript
pi.appendEntry("docker-task", {
  taskId: "task-001",
  container: "agent-user-001",
  status: "completed",
});
```

重要：

`appendEntry()` 写入的自定义 Entry **不会进入 LLM 上下文**。

它适合保存：

-   扩展状态
-   任务 ID
-   UI 卡片数据
-   外部系统关联信息

如果希望内容进入模型上下文，应使用 `sendMessage()` 或
`sendUserMessage()` 等消息接口。

## 12.3 扩展状态需要考虑 Session 分支

Pi 的 Session 是树状结构。

如果扩展有需要随对话分支变化的状态，应该根据当前活动分支重建状态，而不是简单地使用一个永远累加的全局数组。

官方建议：需要与工具结果绑定的状态，可以存放在 Tool Result 的 `details`
中，再从当前分支重建。

------------------------------------------------------------------------

# 13. 接入模型 Provider 和 MCP

## 13.1 注册 Provider

如果你有自己的模型网关，例如 Magpie，可以通过 Provider 接入。

``` typescript
pi.registerProvider("magpie", {
  name: "Magpie",
  baseUrl: "http://127.0.0.1:3425/v1",
  apiKey: "YOUR_API_KEY",
  api: "openai-completions",

  models: [
    {
      id: "deepseek-model",
      name: "DeepSeek Model",
      reasoning: true,
      input: ["text", "image"],
      cost: {
        input: 0,
        output: 0,
        cacheRead: 0,
        cacheWrite: 0,
      },
      contextWindow: 128000,
      maxTokens: 8192,
    },
  ],
});
```

注意：上面是 Provider 配置结构示意。实际 API 类型、模型
ID、上下文长度、最大输出 Token 和鉴权方式，需要与你的网关兼容。

Provider 注册后，可以在 Pi 中选择对应模型。

## 13.2 注册 MCP Server

Extension 也可以注册 MCP Server：

``` typescript
pi.registerMcpServer("my-mcp", {
  // 按当前 Pi 版本的 MCP Server 配置类型填写
});
```

具体配置字段请查阅官方 MCP 文档。

MCP 和 Extension Tool 的区别：

-   Extension Tool：直接在 Pi 进程中注册工具实现。
-   MCP：通过 MCP 协议连接外部工具服务。

------------------------------------------------------------------------

# 14. UI 扩展

## 14.1 通知

``` typescript
ctx.ui.notify("任务完成", "info");
```

类型通常包括：

-   `info`
-   `warning`
-   `error`

## 14.2 确认框

``` typescript
const ok = await ctx.ui.confirm(
  "确认操作",
  "确定要删除这个容器吗？",
);

if (!ok) {
  return;
}
```

## 14.3 选择框

``` typescript
const selected = await ctx.ui.select(
  "选择容器",
  [
    "agent-user-001",
    "agent-user-002",
    "agent-user-003",
  ],
);

if (selected) {
  console.log("选择了：", selected);
}
```

## 14.4 状态栏

``` typescript
ctx.ui.setStatus("docker", "Docker: 正在检查");
```

## 14.5 Widget

``` typescript
ctx.ui.setWidget("docker", [
  "Docker Monitor",
  "Containers: 12",
  "Running: 10",
  "Stopped: 2",
]);
```

注意：终端专用 UI 功能需要检查运行模式。可以使用：

``` typescript
if (ctx.mode === "tui") {
  // 执行 TUI 专用逻辑
}
```

如果是确认框、通知等功能，可以先检查：

``` typescript
if (ctx.hasUI) {
  // 当前模式支持 UI
}
```

------------------------------------------------------------------------

# 15. 实战：把外部任务交给 Pi Agent

这部分与你之前研究的 `pi-better-openai` 最相关。

假设外部语音服务已经完成语音识别或意图判断，现在需要让当前 Pi Agent
执行任务。

## 15.1 最简单的任务注入

``` typescript
pi.sendMessage(
  {
    customType: "external-task",
    content: "检查 Docker 容器 agent-user-001 是否正在运行",
    display: true,
    details: {
      taskId: "task-001",
      source: "voice",
    },
  },
  {
    triggerTurn: true,
    deliverAs: "steer",
  },
);
```

这一步只是把任务放入当前 Pi Session 并触发或排队执行。

真正的任务执行仍然由 Pi Agent Loop 完成。

## 15.2 监听任务执行

``` typescript
pi.on("agent_start", () => {
  console.log("Agent 开始执行");
});

pi.on("tool_execution_start", (event) => {
  console.log("开始执行工具：", event.toolName);
});

pi.on("tool_execution_update", (event) => {
  console.log("工具执行进度：", event.partialResult);
});

pi.on("tool_execution_end", (event) => {
  console.log("工具执行结束：", event.toolName);
});

pi.on("message_end", (event) => {
  if (event.message.role === "assistant") {
    console.log("Assistant 消息结束");
  }
});

pi.on("agent_settled", () => {
  console.log("Agent 已完全空闲");
});
```

## 15.3 任务委派的完整逻辑

``` text
外部 Voice Service
       │
       │ 生成任务
       ▼
Pi Extension
       │
       │ pi.sendMessage()
       ▼
Pi Session
       │
       ▼
Agent Loop
       │
       ├── Model Request
       │
       ├── Tool Call
       │
       ├── Tool Result
       │
       └── Final Answer
               │
               ▼
       Extension Events
               │
               ▼
       Voice Service
```

需要特别注意：Extension
监听到事件，并不意味着它自动知道该事件属于哪个外部任务。实际开发时，应自己维护
`taskId` 与 Session、消息或调用之间的关联关系。

------------------------------------------------------------------------

# 16. 实战：监听 Agent 执行过程

下面给出一个简单的监控扩展示例。

文件：`agent-monitor.ts`

``` typescript
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
  let runStartedAt = 0;

  pi.on("agent_start", async (_event, ctx) => {
    runStartedAt = Date.now();

    console.log({
      event: "agent_start",
      sessionId: ctx.sessionManager.getSessionId(),
      model: ctx.model?.id,
      cwd: ctx.cwd,
    });
  });

  pi.on("tool_execution_start", async (event, ctx) => {
    console.log({
      event: "tool_execution_start",
      sessionId: ctx.sessionManager.getSessionId(),
      toolName: event.toolName,
      toolCallId: event.toolCallId,
      args: event.args,
    });
  });

  pi.on("tool_execution_update", async (event) => {
    console.log({
      event: "tool_execution_update",
      toolName: event.toolName,
      partialResult: event.partialResult,
    });
  });

  pi.on("tool_execution_end", async (event) => {
    console.log({
      event: "tool_execution_end",
      toolName: event.toolName,
      toolCallId: event.toolCallId,
      isError: event.isError,
      durationMs: event.durationMs,
    });
  });

  pi.on("agent_settled", async (event, ctx) => {
    console.log({
      event: "agent_settled",
      sessionId: ctx.sessionManager.getSessionId(),
      aborted: event.aborted,
      durationMs: Date.now() - runStartedAt,
    });
  });
}
```

这个示例主要用于理解事件。生产环境中建议使用结构化日志，并处理多次
Run、取消、异常和时间统计，不能只用一个全局 `runStartedAt`
来追踪并发任务。

------------------------------------------------------------------------

# 17. 开发时容易踩的坑

## 17.1 Extension 不是 HTTP API

错误理解：

``` text
FastAPI
   │
   └── 直接调用 pi.sendMessage()
```

如果 FastAPI 和 Pi 不在同一个进程，不能直接这样调用。

可以选择：

-   Pi RPC：由外部程序向独立 Pi 进程发送命令。
-   Pi SDK：在自己的 Node.js/TypeScript 程序中创建和管理 Agent Session。
-   自建桥接服务：Extension 连接 FastAPI，通过 HTTP、WebSocket
    或消息队列交换任务和事件。

## 17.2 不要把 agent_end 当成最终完成

`agent_end` 之后 Pi 可能继续重试或处理排队消息。

如果需要判断 Agent 是否彻底空闲，使用 `agent_settled`。

## 17.3 message_end 不等于任务完成

一条 Assistant 消息可能只是中间消息，后面还有 Tool Call 或新的模型请求。

不要收到第一条 `message_end` 就立即向用户报告任务成功。

## 17.4 sendMessage 和 sendUserMessage 不要混用

-   `sendMessage`：扩展自定义消息。
-   `sendUserMessage`：真正的用户消息。

如果你要模拟用户输入，优先使用 `sendUserMessage`。

如果你要传递扩展内部的任务或上下文，可以考虑 `sendMessage`。

## 17.5 Agent 正在执行时要明确消息交付方式

`sendUserMessage()` 在 Agent 正在执行时，必须指定
`deliverAs`，否则消息会被拒绝。

`sendMessage()` 也应该根据任务的交互意图选择 `steer`、`followUp` 或
`nextTurn`。

## 17.6 事件处理器不要做太重的工作

例如 `message_update`、`provider_stream_event` 会频繁触发。

不要在每次流式更新里都执行耗时的 HTTP 请求或复杂计算，否则可能拖慢 Agent
的响应。

可以把事件写入内部队列，再由后台消费者处理。

## 17.7 注意 Extension 的运行权限

Extension 在 Pi 进程内部运行，具有 Pi 进程本身的操作系统权限。

因此：

-   不要随便加载来源不明的扩展。
-   不要把 API Key、OAuth Token 写进日志。
-   对外部任务做身份验证和权限校验。
-   对删除容器、修改文件、执行 Shell 等操作增加权限控制。
-   不要把项目级 Extension 当作安全沙箱。

## 17.8 注意 UI 运行模式

Pi 不只有 TUI 模式，还支持 RPC、JSON 和 Print 模式。

调用 UI 前检查：

``` typescript
if (ctx.hasUI) {
  ctx.ui.notify("任务完成", "info");
}
```

需要终端组件时检查：

``` typescript
if (ctx.mode === "tui") {
  // TUI 专用逻辑
}
```

## 17.9 长连接和后台资源要正确清理

不要在 Extension
工厂函数中无条件启动长期后台任务、Socket、文件监听器或定时器。

通常应该在 `session_start` 中启动 Session 级资源，在 `session_shutdown`
中关闭它们。

------------------------------------------------------------------------

# 18. 建议的学习路线

建议按下面的顺序学习，不需要一开始就把全部 API 看完。

### 第一阶段：入门

1.  写一个最小 Extension。
2.  学会 `pi.on()`。
3.  学会 `pi.registerCommand()`。
4.  学会 `ctx.ui.notify()`。

目标：能写一个有命令、有事件监听的扩展。

### 第二阶段：Tool 开发

1.  学习 TypeBox。
2.  学习 `pi.registerTool()`。
3.  学习 `execute()` 的参数。
4.  学习 `onUpdate()`。
5.  学习错误处理和取消信号。

目标：给 Agent 增加 Docker、HTTP API 等工具。

### 第三阶段：Agent 控制

1.  学习 `pi.sendMessage()`。
2.  学习 `pi.sendUserMessage()`。
3.  理解 `steer` 和 `followUp`。
4.  学习 `agent_start`、`agent_end`、`agent_settled`。
5.  学习 `message_update` 和 Tool 生命周期事件。

目标：从扩展内部向 Agent 注入任务，并监控执行过程。

### 第四阶段：高级扩展

1.  学习 Session 数据结构。
2.  学习 `pi.appendEntry()`。
3.  学习 Provider 注册。
4.  学习 MCP Server 注册。
5.  学习 `context`、`before_provider_request` 等请求钩子。
6.  学习自定义 UI 和 Renderer。

目标：构建完整的 Agent 集成层。

------------------------------------------------------------------------

# 19. API 快速索引

开发时可以直接从这里查。

  想实现的功能          首选 API / Event
  --------------------- --------------------------------------
  监听 Agent 开始       `pi.on("agent_start")`
  监听 Agent 最终空闲   `pi.on("agent_settled")`
  监听每个 Turn         `turn_start`、`turn_end`
  监听模型流式文本      `message_update`
  监听消息完成          `message_end`
  监听工具开始          `tool_execution_start`
  修改或阻止工具调用    `tool_call`
  监听工具进度          `tool_execution_update`
  修改工具结果          `tool_result`
  监听工具结束          `tool_execution_end`
  注入扩展消息          `pi.sendMessage()`
  模拟用户输入          `pi.sendUserMessage()`
  注册自定义工具        `pi.registerTool()`
  注册斜杠命令          `pi.registerCommand()`
  切换模型              `pi.setModel()`
  注册模型网关          `pi.registerProvider()`
  启用或禁用工具        `pi.setActiveTools()`
  读取 Session          `ctx.sessionManager`
  保存扩展数据          `pi.appendEntry()`
  执行外部程序          `pi.exec()`
  取消当前任务          `ctx.abort()`
  判断 Agent 是否空闲   `ctx.isIdle()`
  等待 Agent 空闲       Command 中的 `ctx.waitForIdle()`
  通知用户              `ctx.ui.notify()`
  请求用户确认          `ctx.ui.confirm()`
  注册 MCP              `pi.registerMcpServer()`
  扩展之间通信          `pi.events.emit()`、`pi.events.on()`

------------------------------------------------------------------------

# 20. 官方资料

建议收藏以下页面：

1.  [Extensions 总文档](https://docs.pi.dev/latest/extensions) ------
    最重要的入口，包含 API、事件、Context、Tool 和 UI。
2.  [How Pi Works](https://docs.pi.dev/latest/how-pi-works) ------ 理解
    Agent Loop、Session 和上下文。
3.  [Build Extensions](https://docs.pi.dev/latest/extensions) ------
    扩展开发指南。
4.  [Use the SDK](https://docs.pi.dev/latest/sdk) ------
    在自己的程序中嵌入 Pi Agent。
5.  [RPC Protocol](https://docs.pi.dev/latest/rpc) ------ 从外部进程控制
    Pi。
6.  [Examples](https://github.com/badlogic/pi-mono/tree/main/packages/coding-agent/examples/extensions)
    ------ 查看实际扩展示例。

> 最后提醒：本文是面向开发者的学习和查阅手册，不是官方 API
> 类型定义的替代品。遇到参数类型、事件返回值、版本差异时，应优先查看官方文档和当前安装版本的
> TypeScript 类型。
