# 日常怎么用

## 在群里派活

- **@ 谁就是谁接活**：`@peiqing_claude_bot 把 ~/projects/foo 的测试修好，跑通了告诉我`
- **接着聊**：直接回复（reply）某个 bot 的消息，不用再 @ 它。
- **长任务**：一条消息最多能连续干 2 小时，期间只要还在输出，会自动延长。更久的任务，说"放后台做：……"，它会转成后台任务，最长 6 小时，做完把结果发回群里。这些时长都可以在 `secrets.env` 里调。
- **看进度**：bot 会实时更新消息、显示正在调用的工具；消息上的表情会标出它现在在哪个阶段。`/tasks@bot` 可以看所有后台任务。
- **Topics**：每个 Topic 是独立的上下文，可以一个项目开一个 Topic。在 Topic 里运行 `/model@bot` 可以只换这个 Topic 用的模型。

## 一键开新的 agent 会话

- **同一个 bot 开一个新的并行会话**：`/session@peiqing_claude_bot 调研一下 X`
  它会起一个名字，比如 `firmowl`，之后用 `@firmowl 再补充一下 Y` 接着跟这个会话聊。原来的上下文不受影响。`/sessions@bot` 可以管理这些会话。
- **指定会话用哪家模型**：`/session@peiqing_claude_bot @codex 修这个 bug`、`/session@bot @opus ……`、`/session@bot @antigravity ……`。前提是这台机器上对应的 CLI 已经登录。
- **再加一个常驻的 bot**（群里多一个 @ 对象）：先在 @BotFather 里建一个新 bot，再让 Claude Code（或者你自己）把它的 token 填进 `secrets.env` 里空着的 `SUBn_*`，最后运行 `step.ps1 gen-config` 和 `step.ps1 service`，几秒钟就会上线。

## 文件和链接

- **发文件给 bot**：发图片、PDF、代码包都行，在说明（caption）里 @ 它；或者回复它的消息时附上文件。
- **bot 发文件给你**：比如"生成一个 CSV 发我"，文件会直接出现在群里。
- **网页链接**：比如"做成网页/报告发我链接"，它会给一个 `https://agenthub.<你的tailnet>.ts.net/<日期-名字>/` 的地址。手机上开着 Tailscale 就能打开，别人打不开。打开根目录 `https://agenthub.<tailnet>.ts.net/` 可以看到所有生成过的页面。

## 共享记忆（跟一个说，大家都知道）

- 说"**大家都记住：**我的论文代号是 X，回复一律用中文"，bot 会把它写进 `~/.ductor/SHAREDMEMORY.md`，同步给所有 bot。
- 只想让某一个 bot 记住的，直接跟它说"记住……"就行，会写进它自己的记忆里。
- 新的会话才会读到最新的共享记忆。想让某个 bot 马上读到，就对它运行一次 `/new@bot`。
- `/memory@bot` 可以查看它现在记得什么。

## bot 之间协作

- "@peiqing_claude_bot 让 codex 用另一种方法实现，然后对比两种方案"：Claude 会把任务交给 Codex，Codex 做完结果回到 Claude，Claude 再汇总给你。
- 每个 bot 都知道群里还有哪些 bot，也知道该怎么委派给它们。

## 常用命令（在群里要加 `@bot名`）

| 命令 | 作用 |
|---|---|
| `/status` | 当前模型、登录状态、会话信息 |
| `/model` | 切换模型或 provider（只影响当前聊天或 Topic） |
| `/effort` | 推理强度（Claude/Codex） |
| `/new` | 清空当前上下文，重新开始 |
| `/stop` / `/interrupt` | 停止当前任务（`/interrupt` 不会清掉排队的消息） |
| `/stop_all` | 紧急刹车：停掉所有 bot 的所有任务 |
| `/session <任务>` / `/sessions` | 开或管理并行会话 |
| `/tasks` | 后台任务 |
| `/memory` | 查看记忆 |
| `/agents` | 所有 bot 的健康状态（在主 bot 里用） |
| `/cron` | 定时任务，比如"每天早上 9 点汇总一下 X" |
| `/upgrade` | 升级 ductor |
| `/where` | 查看 bot 加入了哪些群 |

## 改配置

- 改模型、加减 bot、调时长：改 `secrets.env`（让 Claude Code 运行 `step.ps1 secrets`），然后运行 `step.ps1 gen-config` 和 `step.ps1 service`。
- 也可以直接跟主 bot 说"把 xxx 配置改成 yyy"，它会自己改 ductor 的配置。

---

## 验收清单（装完以后逐项测一遍）

- [ ] 私聊主 bot 发 `/status`，能显示 provider 是 claude，并且已经登录
- [ ] 群里 `@主bot 你好，介绍一下你自己` 有回复
- [ ] 每个子 bot 被 @ 后都能回复（`/status@peiqing_codex_bot` 等）
- [ ] **长任务**：`@主bot 在 ~/projects/demo 写一个带单元测试的小 CLI，跑通测试，每完成一步告诉我` 能看到进度，最后有总结
- [ ] **收文件**：发一个 PDF，说明里写 `@主bot 总结一下`
- [ ] **发文件**：`@peiqing_codex_bot 生成一个 10 行示例数据的 CSV 发给我`
- [ ] **链接**（装了 Tailscale 的话）：`@主bot 把刚才的数据做成网页发我链接`，手机上能打开
- [ ] **共享记忆**：`@主bot 大家都记住：我的测试口令是 banana`，然后 `/new@peiqing_grok_bot`，再问 `@peiqing_grok_bot 我的测试口令是什么？`
- [ ] **委派**：`@主bot 让 codex 用另一种写法实现同一个函数，然后对比`
- [ ] **并行会话**：`/session@主bot 调研一下 X`，会出现一个新的会话名
- [ ] **重启**：重启 Windows → 登录 → 等 1～2 分钟 → `/status@主bot` 有回复
