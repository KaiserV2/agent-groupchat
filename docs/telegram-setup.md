# Telegram 设置（建 bot、建群）

> 小技巧：BotFather 这部分**在电脑上做最方便**。用 Telegram Desktop 或者 web.telegram.org，token 能直接复制粘贴进 Notepad，不用从手机往电脑上倒。

## 1. 每个 agent 建一个 bot

推荐这几个（不想要的可以不建）：

| secrets.env 里的位置 | 背后的 agent | 显示名举例 | 用户名举例（必须以 `bot` 结尾，全网唯一） |
|---|---|---|---|
| `MAIN_TOKEN` | Claude Code（主 bot） | Claude | `peiqing_claude_bot` |
| `SUB1_TOKEN` | Codex | Codex | `peiqing_codex_bot` |
| `SUB2_TOKEN` | Grok Build | Grok | `peiqing_grok_bot` |
| `SUB3_TOKEN` | Antigravity（Gemini） | Gemini | `peiqing_gemini_bot` |
| `SUB4_TOKEN` | 第二个 Claude（可选） | Muse | `peiqing_muse_bot` |

每个 bot 都按下面做一遍：

1. 在 Telegram 里搜 **@BotFather**（认准蓝色认证标），点 Start。
2. 发送 `/newbot`，先输入**显示名**（比如 `Claude`），再输入**用户名**（比如 `peiqing_claude_bot`）。
3. BotFather 会回你一串 **token**，长这样：`1234567890:AAH...`。**这串 token 就是 bot 的密码**，不要发给任何人，包括 Claude Code。
4. **关掉隐私模式**（否则 bot 在群里看不到你 @ 它）：发送 `/setprivacy` → 选这个 bot → 选 **Disable**。
5. （可选）`/setuserpic` 设头像，`/setdescription` 写个简介。

> 如果 bot 已经在群里了才去关隐私模式，要先把它踢出群再重新拉进来，设置才会生效。

## 2. 建群

1. Telegram → **New Group** → 起个名字（比如 `Agents`）→ 搜索并添加你刚建的所有 bot → 创建。
2. **打开 Topics**（推荐）：进群资料 → **Edit（编辑）** → **Topics** 打开。打开后群会升级成超级群，每个 Topic 都是一个独立的上下文，适合一个项目开一个 Topic。
   - 一定要**先开 Topics，再发下面的测试消息**。开 Topics 会改变群 ID。
3. 不需要把 bot 设成管理员，只要上一步关了隐私模式就行。

## 3. 发几条测试消息

这些消息是用来让脚本自动找到你的用户 ID 和群 ID 的：

1. 在群里随便发一句话，比如 `hello`。
2. 分别打开和每个 bot 的私聊，点 **Start**（也就是发 `/start`）。

这时候 bot 不回复是正常的，因为还没启动。

## 4. 把 token 填进 secrets.env

Claude Code 运行 `step.ps1 secrets` 后，会在 Notepad 里打开 `secrets.env`：

- 把 Claude bot 的 token 粘贴到 `MAIN_TOKEN=` 后面，其他的按上面的表格依次填 `SUB1_TOKEN=`、`SUB2_TOKEN=` ……
- 不想启用的 bot，对应的 TOKEN 留空就行。
- `=` 两边不要加空格。填完按 Ctrl+S 保存，关掉 Notepad，告诉 Claude Code"好了"。

## 5. 检查

Claude Code 会运行 `step.ps1 detect-ids`，自动找出你的用户 ID 和群 ID，同时检查：

- 每个 bot 的隐私模式是不是已经关了
- 每个 bot 是不是都在群里
- 群有没有开 Topics

如果最后出现 "To fix"，照着提示修好，再重跑一次就行。

## 小知识

- **bot 互相看不到对方在群里发的消息**，这是 Telegram 的规定。它们之间的协作走的是 ductor 内部通道，比如"@claude 让 codex 做 X"。
- 在有多个 bot 的群里发命令，最好带上 bot 名，比如 `/status@peiqing_codex_bot`，否则所有 bot 都可能响应。
- 可以把别人拉进群看 bot 干活，但只有 `secrets.env` 里允许的用户 ID（默认只有你）能指挥 bot。
