# agent-groupchat：一个 Telegram 群，里面全是能干活的 AI agent

在 Telegram 群里 @ 哪个 bot，就由哪个 agent 接活。每个 bot 背后都是真正的 coding agent CLI（Claude Code、Codex、Grok Build、Antigravity），不是聊天机器人：派一个任务，它会一直做到做完，中途在群里发进度。所有 agent 共享一份记忆，跟一个说过的事，大家都知道。文件可以双向传，做好的网页会以私有链接的形式发给你，手机上直接点开。

```
手机 Telegram ──► Telegram 服务器 ──► ductor（跑在你 Windows 电脑的 WSL 里）
                                         ├─ @你的_claude_bot  → Claude Code
                                         ├─ @你的_codex_bot   → OpenAI Codex CLI
                                         ├─ @你的_grok_bot    → xAI Grok Build
                                         ├─ @你的_gemini_bot  → Google Antigravity (agy)
                                         └─ @你的_claude2_bot → 第二个 Claude（可选）
                         共享记忆：~/.ductor/SHAREDMEMORY.md
                         私有链接：~/agent-hub/public → Tailscale → 只有你的设备能打开
```

底层用的是开源项目 [ductor](https://github.com/PleasePrompto/ductor)。它直接调用各家**官方 CLI**，不伪造客户端，也不转发 token。整套东西装在一个**专用的 WSL2 Ubuntu**（名字叫 `agenthub`）里，不影响你电脑上的其他环境。

---

## 今晚怎么开始

1. 在 Windows 上打开 PowerShell：
   ```powershell
   git clone https://github.com/KaiserV2/agent-groupchat.git
   cd agent-groupchat
   claude
   ```
   （没装 git：`winget install --id Git.Git -e`；没装 Claude Code：`irm https://claude.ai/install.ps1 | iex`）
2. 对 Claude Code 说：**"按 CLAUDE.md 帮我从头装好"**。
3. 它会一步步执行。需要你动手的时候（点 UAC、登录账号、在手机上建 bot），它会停下来告诉你怎么做。整套流程大约 1～1.5 小时，大部分时间在等下载。

装的过程中，任何 token 或密码**都不要发给 Claude Code**。它会帮你在 Notepad 里打开一个私密文件，你自己粘贴进去。

### 在只能 SSH 的 Linux 服务器上（比如实验室的机器）
SSH 进去，clone 这个 repo，运行 `claude`，然后说 **"按 CLAUDE.md 的 Linux server mode 帮我装"**。服务器要用**另外新建的 bot**，因为一个 token 同一时间只能在一台机器上用。这些新 bot 可以拉进同一个群。详见 [docs/linux-server.md](docs/linux-server.md)。

### root 模式（可选）
想让 agent 能用 sudo：Windows 上运行 `step.ps1 agent-sudo`，Linux 服务器上运行 `bash scripts/linux/step.sh agent-sudo`，然后重新跑 `gen-config` 和 `service`。

---

## 你需要准备什么

| 项目 | 用来干什么 | 必须？ | 花费 |
|---|---|---|---|
| 一台 Windows 11 电脑，有管理员权限，能一直开着、联网 | 所有 agent 跑在这台电脑上 | 必须 | — |
| 手机上的 Telegram | 群聊入口 | 必须 | 免费 |
| **Claude Pro/Max** 订阅 | `claude auth login`，主 bot | 必须（主 bot） | 你已有 |
| **ChatGPT** 订阅（Plus/Pro 等） | `codex login`，Codex bot。要先在 ChatGPT → 设置 → 安全 里打开"设备代码登录" | 想要 Codex 就需要 | 已有就不花钱 |
| **The X Subscription：Plus 或更高**（老的 SuperGrok / X Premium+ 也行） | `grok` 登录，Grok bot | 想要 Grok 就需要 | Plus $8/月（年付 $80），包含 Grok Build；目前没有学生优惠。也可以用 xAI API key 按量付费 |
| 一个 **Google 账号** | `agy`（Antigravity）登录，"Gemini" bot | 想要 Gemini 就需要 | 免费账号就能用，额度按周刷新；AI Pro 额度更高 |
| 每个 bot 一个 **BotFather token** | 每个 bot 在群里有独立身份 | 必须 | 免费 |
| （可选）**Tailscale** 账号 + 手机装 Tailscale app | agent 做好的网页，以私有链接的形式发给你 | 想要链接就需要 | 免费 |
| （可选）GitHub 登录（`gh auth login`） | 让 agent 能 push 代码 | 可选 | — |

**不需要任何 API key**，全部用订阅账号登录就行。只有在不想用订阅、想按量付费的时候，才需要在 `secrets.env` 里填 key。

Telegram 的用户 ID 和群 ID 不用你自己去查，脚本会自动找出来。

> 关于 Gemini：Google 从 2026-06-18 起，Gemini CLI 不再支持 Google 账号登录（包括 AI Pro/Ultra），只能用付费 API key。所以这里的 "Gemini" bot 用的是它的继任者 **Antigravity CLI（`agy`）**，用 Google 账号登录。

---

## 需要你亲自动手的地方

| 什么时候 | 做什么 | 大约用时 |
|---|---|---|
| 装 WSL 时 | 点 UAC 的"是"；如果提示重启，就重启一次 | 2 分钟 |
| 建好 Ubuntu 后 | 在弹出的窗口里设 Linux 用户名和密码 | 1 分钟 |
| 登录各家 CLI | 在 Ubuntu 窗口里依次运行 `claude auth login`、`codex login --device-auth`、`grok`、`agy`，在浏览器里点同意 | 10 分钟 |
| 手机上 | 在 @BotFather 里建 bot、关掉隐私模式、建群、开 Topics、把 bot 拉进群（[详细步骤](docs/telegram-setup.md)） | 10 分钟 |
| 填 token | 在 Notepad 里粘贴 token 并保存 | 2 分钟 |
| 可选 | Tailscale：`sudo tailscale up` 登录一次，手机装 app | 5 分钟 |

---

## 装好之后怎么用

- `@xxx_claude_bot 把这个 repo 的测试修好，跑通了告诉我`：长任务会一直做，群里能看到实时进度。
- 回复某个 bot 的消息，不用 @ 也能接着聊。
- **一键开一个新的 Claude 会话：**`/session@xxx_claude_bot 调研一下 xxx`，会多出一个独立的上下文，比如叫 `firmowl`，之后用 `@firmowl ……` 跟它接着聊。
- 每个 Topic 是一个独立的上下文，可以一个项目开一个 Topic。
- **发文件：**附件的说明里 @ 某个 bot。**收文件：**agent 会直接把文件发回群里。
- **链接：**"做成网页发我链接"，它会给一个 `https://agenthub.xxx.ts.net/...` 的地址，手机上直接打开。
- **共享记忆：**"大家都记住：……"，所有 bot 都会知道。
- **bot 之间委派：**"@claude_bot 让 codex 给这个模块写测试"。

更多用法和验收清单见 [docs/daily-usage.md](docs/daily-usage.md)。

---

## 安全与合规

- 只有**你的 Telegram 账号**能指挥这些 bot（`allowed_user_ids`），只在**你的群**里响应（`allowed_group_ids`）。别人就算进了群，也指挥不了。
- agent 是在"不弹权限确认"的模式下运行的，这样才能一直干活。所以它们被关在专用 WSL 里，加固之后连 `C:\` 都看不到，也启动不了 Windows 程序。
- 发给 bot 的内容会经过 Telegram 服务器（bot 和群聊都不是端到端加密），别发特别敏感的东西。
- 合规：ductor 只运行各家的官方 CLI。Anthropic 从 2026 年起禁止第三方工具使用订阅的 OAuth token，但这里用的就是官方的 `claude` 本身，风险低得多。即便如此，7×24 小时多 agent 跑，量大了还是可能碰到用量上限。最稳妥的做法是 Claude 改用 API key（填 `ANTHROPIC_API_KEY`）。请自己判断。

---

## 目录

```
CLAUDE.md                 给 Claude Code 的安装 runbook（分阶段，可以中断续做）
docs/telegram-setup.md    手机上建 bot、建群的详细步骤
docs/logins.md            每个 CLI 怎么登录，以及常见的坑
docs/daily-usage.md       日常用法 + 验收清单
docs/troubleshooting.md   常见问题
docs/linux-server.md      在只能 SSH 的 Linux 服务器上安装
scripts/windows/step.ps1  Windows 上所有步骤的统一入口
scripts/linux/step.sh     Linux 服务器上所有步骤的统一入口
scripts/wsl/              在 WSL / Linux 里执行的安装、配置、检查脚本（两种模式共用）
templates/                secrets.env 模板、共享记忆模板
```
