# 外部 ticket 系统：怎么取、怎么回、怎么关

> 给**审查席**（开发席不碰）。需求方有时用一套外部 ticket 系统随手记想法和 bug（带截图、附件），攒一批交给审查席。
> 这一份讲**通用的用法**：哪套系统、在哪个地址，都登记在本项目的 `ops/machines.json`（`services`），这里一个地址都不写。
> 出处：一个消费项目的需求方 2026-12-11 定的规矩，审查席当天实测走通。

## 一、它是什么、谁用

- 对外一般是一个 **MCP 接口**（HTTP · JSON-RPC）加一份**操作规矩**（Skill，服务端带版本号）。工具名以服务端 `tools/list` 为准；
  下文举例用的 `server_info`、`whoami`、`ticket_list`、`ticket_get`、`ticket_export`、`ticket_comment`、`ticket_transition`、`ticket_assign` 是实测那一套的名字。
- **一个令牌＝一个项目＋一个席位**。
- **只有需求方和审查席用它。开发席不碰**：开发只对审查席立的任务和 bug（需求方原话：「开发不需要管这套东西，开发只对你的任务，这套东西只是我和你用」）。
- 换一套系统、换地址：只改 `ops/machines.json` 那一条和身份文件，本文与脚本一个字不动。

## 二、使用规矩（需求方定的）

1. **ticket 是输入，不是任务**：任务号不用一条条对应 ticket 号；几条 ticket 可以整理成一件活。
2. **不需要做的，直接回复说明并关闭。**
3. **记住对应关系；活关了，ticket 也关**——免得下次又读到一堆重复的 open。
4. **有疑问在会话里问需求方；定了再把「问题＋结论」写回 ticket。**
5. **附件要一起取**：做到「读得到所有要做的东西、能反馈、做完能标记」。
6. **该回复就回复、该补就补**：处理完或觉得有问题，在 ticket 里补结论、改状态。
7. **接手就指派给自己**：除了改状态、回复、评论，执行者要指定成自己（需求方 2026-12-11 在一条 ticket 里提的）。

| 时机 | 对 ticket 做什么 |
|---|---|
| 读到一批 | 全量拉下来（含附件），先跟需求方核对理解，再动手 |
| 转成活 | 补一条说明：转成了哪件活、审查席怎么判断的；状态 `open → in_progress`，**执行者指派给自己**。几条合一件活，每条都写 |
| 不需要做 | 补一条说明为什么，直接关 |
| 有疑问 | 会话里问需求方；有了结论再把「问题＋结论」补进 ticket |
| 活关了 | 审查席复测过、有提交号之后，补一条「怎么验的、哪次提交」，再关；**没复测的不关** |

- **对应关系**记在审查席自己的一份表：草稿区按命名规矩放 `claude-outputs/reviewer/<建表日期>-ticket对应表.md`，建一次就一直用这一份（ticket → 活 → 活的状态 → ticket 关没关）。
  任务卡、bug 单的「来源」写上 ticket 号，方便追。
- **收件簿照记**：需求方在 ticket 里说的话也进 `product/requirements/inbox.md`，写明 ticket 号；原话太长就摘头、注明「全文见 ticket」。
- **附件进仓库前先看一眼**：公开仓库里，别人的照片、内网地址、演示账号不要提交，必要时裁掉。

## 三、怎么连：先直连，连不上再走 runner

**开场先做两件**（Skill 要求）：`server_info` 比 Skill 版本（旧了提醒需求方重下）；`whoami` 确认项目和席位对。

### 1. 能直连就直连（首选）

- 你用的 AI 工具里**已经挂上了这套系统的 MCP**（需求方照系统的接入说明加进了 agent 配置），或会话自带的 shell **能直接访问**登记的地址——
  就直接调工具，**不经 runner**。判据很简单：`server_info` 调一次拿得到结果，就是通的。
- 直连时令牌由那个工具的配置管，**照样不进仓库、不进 ticket、不在会话里复述**。

### 2. 连不上时走 runner（`docs/guide/seat-runner.md`，不用审批）

典型情况：**云端会话**能用的 MCP 只能连公网地址，会话的 shell 也进不了需求方的局域网，而 ticket 服务在局域网里。
runner 以需求方账号跑在他的机器上，局域网通，所以：**一件事一个快作业**（作业文件第二行 `nowait`）。

**① 登记地址**——`ops/machines.json` 的 `services` 加一条（只记地址和身份名，**不记令牌**）：

```json
{ "id": "tickets", "name": "<哪套 ticket 系统>", "host": "<地址>", "port": 0, "protocol": "http",
  "mcp_path": "/api/mcp", "identity": "<身份名>", "identity_file": "<可选，身份文件路径，默认 ~/.tickets/identities.json>",
  "status": "in-use", "notes": ["<谁搭的、给哪一席用>"] }
```

**② 身份放需求方本机**（不在仓库）：`identity_file` 那份 JSON，一条一个身份：
`{"identities":[{"name":"<身份名>","project":"<项目键>","seat":"<席位>","token":"<令牌>"}]}`。
第一次由需求方自己写，或经一次快作业写入、写完删掉临时放令牌的文件。**令牌不进仓库、不进 ticket、不进日志、不在会话里复述。**

**③ 快作业里引共用小库** `ops/scripts/ticket-mcp.ps1`（**各席、各项目共用这一份，不要每席自己拷**）：

```powershell
. .\ops\scripts\ticket-mcp.ps1 -Service tickets        # 地址、身份都从 ops/machines.json 取
$out = 'tmp\reviewer\<日期>-<n>'; New-Item -ItemType Directory -Force $out | Out-Null
Tk-Init
Tk-Save "$out\server_info.json" (Tk-Call 'server_info')
Tk-Save "$out\whoami.json"      (Tk-Call 'whoami')
Tk-Save "$out\tools.json"       (Tk-Tools)              # 换了系统先看工具名
```

- **全量拉取**：`ticket_list`（不加条件拉一遍，再按各状态各拉一遍取并集；有分页就翻页）→ 每条 `ticket_get` 存 JSON、`ticket_export` 存 md →
  按 `attachments[].url` 用 `Tk-Download` 下载，存成 `tickets/<KEY>/att-<两位编号>-<文件名>`。
- **写回也走快作业**：脚本读一份「要做什么」的清单（补充评论、改状态），逐条调写工具，结果写回本席目录；会话里读结果核对。

### 踩过的坑（`ticket-mcp.ps1` 里都处理了）

- Windows PowerShell 5.1 里 `$args` 是保留变量，函数参数别叫这个名字；
- 响应体按 UTF-8 自己解码（`RawContentStream`），不然中文乱；
- 服务端可能回 `text/event-stream`，取最后一行 `data:` 的 JSON；
- 附件链接常是**签名链接、会过期**（实测 24 小时）：过期了重新 `ticket_get` 拿新的；
- 地址只在 `ops/machines.json`：文档、脚本、ticket 补充里都不写 IP（`check-paths` 守门）。

## 四、口令

需求方说 **`看 ticket`**：审查席全量拉一遍（先直连，不通走 runner），回一张小结——几条新的、几条转成活、几条要关、几条有疑问（疑问当场问）。
