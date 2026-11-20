# 常见问题排查

先跑这两个，大部分问题都能看出端倪：
- `step.ps1 status`：工具、登录、服务、文件的完整体检（不会显示任何密钥）
- `step.ps1 logs`：ductor 最近 200 行日志

## bot 不回复

| 现象 | 原因和解决 |
|---|---|
| 私聊也不回 | 服务没在跑：`step.ps1 service`；token 填错了：日志里会有 `Unauthorized`，检查 `secrets.env` |
| 私聊会回，群里不回 | 1）群里要 @ 它，或者回复它的消息（开着 `group_mention_only`）；2）隐私模式没关：@BotFather → `/setprivacy` → Disable，然后踢出群再拉回来；3）群 ID 不对：`step.ps1 detect-ids`，再 `gen-config`、`service` |
| 日志里出现 `TelegramConflictError` | 同一个 token 被两个程序同时在用：两个 bot 填了同一个 token，或者 ductor 被启动了两次。检查 `secrets.env`，然后 `step.ps1 restart-wsl` |
| 某个子 bot 不回，其他都正常 | 那个 CLI 没登录或者额度用完了：`step.ps1 status` 看 Provider logins；`/agents@主bot` 看健康状态 |
| 回复 "auth" / "login" 相关的报错 | 凭证过期了：打开 Ubuntu 窗口重新登录（见 `docs/logins.md`）。Claude 反复过期的话，用 `claude setup-token` |

## 电脑重启以后 bot 全都下线了

- 开机后必须**登录一次 Windows**，保活任务是在登录时启动的。登录之后锁屏没关系。
- 看保活任务：`step.ps1 status` 最后一行；也可以打开"任务计划程序"，找到 `AgentHub-WSL-KeepAlive`。
- 看保活日志：`%LOCALAPPDATA%\AgentHub\keepalive.log`
- 想连登录都省掉：用微软官方的 **Sysinternals Autologon** 设置开机自动登录。它会把密码加密存在本机，有一定安全代价，请自己权衡。
- Windows 更新后半夜自动重启的问题：设置 → Windows 更新 → 高级选项 → 设置"活动时间"。

## WSL 相关

- **`$'\r': command not found`**：脚本被转成了 CRLF 换行。运行 `step.ps1 sync`，它会自动把换行修好。
- **systemd 没启用**：`step.ps1 restart-wsl`，再跑 `step.ps1 root-base`。
- **加固后要访问 C 盘**：`step.ps1 unharden`，用完再 `step.ps1 harden`。
- **想彻底重来**：`wsl --unregister agenthub`（**会删除 WSL 里的所有东西**，包括登录凭证和配置），然后从 `create-distro` 开始。
- **卸载保活任务**：在 PowerShell 里运行 `Unregister-ScheduledTask -TaskName AgentHub-WSL-KeepAlive -Confirm:$false`

## PowerShell 相关

- **"无法加载文件，因为在此系统上禁止运行脚本"**：一定要用 `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\windows\step.ps1 <step>` 这种方式调用。
- **keepalive 提示拒绝访问**：右键 PowerShell → "以管理员身份运行"，cd 到 repo，再跑一次 `step.ps1 keepalive`。
- **中文乱码**：脚本输出都是英文；README 和 docs 在 VS Code 或浏览器里看。

## 各个 CLI

- **Grok 装不上**：在 Ubuntu 窗口里手动跑 `curl -fsSL https://x.ai/cli/install.sh | bash` 看具体错误；装好后再跑一次 `step.ps1 user-tools`，它会自动把 `grok` 链接到 `~/.local/bin`。
- **Codex 设备码登录失败**：确认已经在 ChatGPT 的 Security 设置里打开了 device code 登录；或者改用普通的 `codex login`。
- **agy 每次都要重新登录**：用 `GEMINI_API_KEY`（见 `docs/logins.md`）。
- **agy 提示额度用完**：免费账号和 Plus 的额度每周刷新，等刷新，或者换 AI Pro。

## 链接打不开

- 手机上的 Tailscale 要打开，并且和电脑登录的是同一个账号。
- `step.ps1 status` 里能看到 `public base: https://...`；看不到就重跑 `step.ps1 tailscale-serve`。
- 第一次用 Serve，要在 Tailscale 后台打开 HTTPS；`tailscale-serve` 会打印一个链接，点开启用就行。

## 升级

- ductor：在主 bot 里发 `/upgrade`，或者 `pipx upgrade ductor`。本 repo 测试过的版本是 0.20.1，升级后如果有问题，用 `pipx install --force ductor==0.20.1` 回退。
- Claude Code 会自动更新；Codex：`npm i -g @openai/codex@latest`；agy：`agy update`。

## 安全提醒

- 不要把 `secrets.env`、`~/.ductor/config/config.json`、`~/.ductor/agents.json` 的内容发给任何人，里面有 bot token。
- token 泄露了：在 @BotFather 里 `/revoke` 重新生成，填进 `secrets.env`，然后 `gen-config` + `service`。
- agent 读网页、读不可信文件的时候，可能会被里面的文字"指使"（prompt injection）。别让它们处理来路不明的内容并同时去做重要操作。
