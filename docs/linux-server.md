# 在 Linux 服务器上装（只能 SSH、没有屏幕）

适用于实验室那种只能 SSH 登录的 Ubuntu/Debian 服务器。和 Windows 版用的是同一套 bot、同一个 ductor，只是 WSL、保活任务、加固这些步骤全都不用做：服务器本来就一直开着，SSH 断开以后 ductor 也会继续跑（靠 systemd linger）。

## 先记住一条：这台服务器要用**新的 bot**

一个 bot token 同一时间只能被**一台机器**使用。两台机器拿同一个 token 一起收消息，Telegram 会报 `409 Conflict`，两边互相把对方挤下线。

所以要在 @BotFather 里给服务器**另外建几个 bot**（比如 `peiqing_lab_claude_bot`），拉进**现在这个群**就行，不用新建群。群里 @ 家里的 bot，就是家里电脑在干活；@ 实验室的 bot，就是服务器在干活。

两台机器是两套独立的 ductor：
- 共享记忆不会跨机器同步
- bot 之间的委派只在同一台机器内有效

## 怎么开始

```bash
ssh 你的服务器
tmux new -s setup          # 强烈建议：SSH 断了，tmux 里的东西也不会停
git clone https://github.com/KaiserV2/agent-groupchat.git
cd agent-groupchat
curl -fsSL https://claude.ai/install.sh | bash     # 服务器上还没有 Claude Code 的话
claude                                             # 登录时它会打印一个链接，在笔记本上打开
```
然后对 Claude Code 说：**"按 CLAUDE.md 的 Linux server mode 帮我装"**。

另开一个 SSH 窗口，或者在 tmux 里按 `Ctrl+B` 再按 `%` 分屏。下面需要你亲手输入的命令，都在这个窗口里做。

## 需要你亲手做的事

### 1. 开 root 模式（只需要输一次 sudo 密码）
```bash
cd ~/agent-groupchat && bash scripts/linux/step.sh agent-sudo
```
这一步给你的账号配上免密码 sudo。之后 Claude Code 能自己执行所有需要 root 的步骤，群里的 agent 也能用 sudo。
- 想撤销：`bash scripts/linux/step.sh agent-sudo-off`
- 注意：这样一来，能指挥 bot 的人（只有你）就相当于拥有这台服务器的 root 权限。共享服务器上请自己掂量。

### 2. 各家 CLI 的登录
在没有屏幕的机器上登录，基本都是"服务器打印一个链接，你在笔记本或手机上打开登录，再把代码粘贴回 SSH 终端"：

| CLI | 命令 | 备注 |
|---|---|---|
| Claude Code | `claude auth login` | 打开链接、授权，把页面上的 code 粘贴回来。备用办法：在任何一台机器上运行 `claude setup-token` 生成长期 token，填到 `secrets.env` 的 `CLAUDE_CODE_OAUTH_TOKEN=` |
| Codex | `codex login --device-auth` | 本来就是给无屏幕机器设计的。先在 ChatGPT → Settings → Security 里打开 device code 登录。备用办法：把家里那台的 `~/.codex/auth.json` 用 scp 拷过来（OpenAI 官方允许这样做） |
| Grok | `grok` | 如果它非要在本机打开浏览器才能登录，就改用 `XAI_API_KEY`，或者先不装 Grok |
| agy | `agy` → Google OAuth | 远程环境下会打印链接和代码 |
| GitHub（可选） | `gh auth login` | 选 "Login with a web browser"，在笔记本上输入它给的代码 |

**如果某个登录需要回调本机端口**（浏览器最后跳到 `localhost:端口`）：在笔记本上用 `ssh -L 端口:localhost:端口 你的服务器` 重新连一次，然后在这个连接里重新运行登录命令。比如普通的 `codex login` 用的是 1455 端口。

### 3. Telegram
- 在 @BotFather 里给服务器建新的 bot，每个都执行 `/setprivacy` → Disable。
- 把新 bot 拉进现在的群，在群里发一句话，再分别私聊每个新 bot 点 Start。

### 4. 填 token
```bash
nano ~/agent-hub/secrets.env
```
把新 bot 的 token 粘贴到 `MAIN_TOKEN=`、`SUB1_TOKEN=` …… 后面。保存按 `Ctrl+O` 再按回车，退出按 `Ctrl+X`。

也可以在笔记本上写好再传过去：`scp secrets.env 你的服务器:~/agent-hub/secrets.env`。

### 5.（可选）私有链接
如果服务器要发网页链接，Tailscale 的主机名要和家里那台区分开：
```bash
sudo tailscale up --hostname=agenthub-lab
```

## 常用命令
在 repo 目录下运行 `bash scripts/linux/step.sh <命令>`：

| 命令 | 作用 |
|---|---|
| `status` | 体检（不会显示任何密钥） |
| `logs` | 最近的日志 |
| `restart` | 重启 ductor |
| `gen-config` + `service` | 改完 `secrets.env` 以后让配置生效 |

## 不是 Ubuntu/Debian 怎么办
`root-base` 是用 apt 装软件的。如果是 Rocky、CentOS 这类系统，需要自己装好 git、curl、jq、python3、pipx、Node.js 22 以上、tmux，然后运行 `sudo loginctl enable-linger $USER`，再从 `user-tools` 继续往下做。
