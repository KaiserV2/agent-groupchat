# 各个 agent CLI 的登录

全部在 **Ubuntu（agenthub）窗口**里操作，Claude Code 运行 `step.ps1 open-terminal` 就会打开这个窗口。每个只需要登录**一次**：凭证存在 WSL 里，会自动续期，重启电脑也不用重新登录。

登录链接一般会自动在 Windows 浏览器里打开（靠的是 `wslview`）。没打开的话，在终端里选中链接，右键复制，粘贴到浏览器。

登录完回到 Claude Code，让它运行 `step.ps1 status`。"Provider logins" 里你要用的每一项都应该显示 `authenticated`。

---

## Claude Code（主 bot）

```bash
claude auth login            # 用 Claude Pro/Max 订阅登录（默认）
claude auth status --text    # 确认已登录
```
- 浏览器里点授权。如果页面显示一串 code，复制回终端粘贴。
- 想走 API 按量计费：`claude auth login --console`，或者在 `secrets.env` 里填 `ANTHROPIC_API_KEY`。
- 如果后台服务老是提示 Claude 认证过期：运行 `claude setup-token` 生成一个长期 token（需要订阅），把它填到 `secrets.env` 的 `CLAUDE_CODE_OAUTH_TOKEN=`，然后让 Claude Code 重新跑 `gen-config` 和 `service`。

## Codex（OpenAI）

1. **先在 ChatGPT 里打开设备代码登录**：ChatGPT（网页）→ Settings → Security → 打开 Codex 的 **device code** 登录选项。
2. 在终端里：
   ```bash
   codex login --device-auth    # 显示一个网址和一次性代码（15 分钟内有效）
   codex login status           # 确认已登录
   ```
3. 在任何设备的浏览器里打开那个网址，输入代码就行。
- 设备代码登录用不了的话，可以试试普通的 `codex login`（会弹浏览器，通过 localhost:1455 回调；WSL 一般能自动转发）。
- 想用 API key：在 `secrets.env` 里填 `OPENAI_API_KEY`。

## Grok Build（xAI）

需要 **The X Subscription 的 Plus（$8/月）或更高档**，这是 2026-10-12 起 Grok 的新订阅体系；之前订阅了 SuperGrok 或 X Premium+ 的老用户也可以用。目前没有学生优惠。
```bash
grok          # 第一次启动会打开浏览器登录；登录完回到终端
/exit         # 退出（或者按 Ctrl+C）
grok models   # 能列出模型，就说明登录成功了
```
- 没有订阅，或者浏览器登录走不通：在 `secrets.env` 里填 `XAI_API_KEY`（在 xAI 控制台申请，按量付费）。
- 安装失败（比如提示权限不够）：在这个窗口里自己运行 `curl -fsSL https://x.ai/cli/install.sh | bash`，看看具体报什么错。

## Antigravity（agy，"Gemini" bot）

任何 Google 账号都能用。免费账号和 AI Plus 的额度每周刷新；AI Pro/Ultra 的额度更高，每 5 小时刷新。
```bash
agy           # 选 "1. Google OAuth" → 浏览器登录 → 把页面上的 code 粘贴回终端
/exit
```
- 如果每次运行 agy 都要求重新登录（WSL 里没有系统钥匙串，可能存不住凭证）：改用 Gemini API key，在 `secrets.env` 里填 `GEMINI_API_KEY`，Antigravity 也支持 API key 模式。

## GitHub（可选，让 agent 能 push 代码）

```bash
gh auth login     # GitHub.com → HTTPS → Login with a web browser
gh auth status
```

---

### 为什么不能让 Claude Code 帮我登录？
登录要在浏览器里输入账号、点授权，Claude Code 的命令行工具没法帮你完成这些交互，而且你的账号密码也不应该经过它。所以这一步留给你自己做，大概 10 分钟。
