# agent-groupchat: setup runbook for Claude Code

> **Where this runbook applies:** Claude Code running either
> - on the owner's **Windows PC** → follow **Phases** below, or
> - on a **Linux server the owner reaches over SSH** (Ubuntu/Debian, not WSL) → follow **Linux server mode** at the end.
>
> Anywhere else (a cloud session, a Mac, or inside the `agenthub` WSL distro itself), **do not run setup steps**. Only read or edit files when asked.

## What you are building

The owner (Peiqing) wants one **Telegram group** where they @mention different AI bots. Each bot is a **real coding agent CLI** running headless, not a chat model: Claude Code, OpenAI Codex, xAI Grok Build, and Google Antigravity (`agy`, which replaced Gemini CLI for Google-account users). The pieces:

```
Phone (Telegram app) ──► Telegram ──► ductor (Python bridge, systemd user service)
                                        │  one Telegram bot per agent, shared memory, file in/out
                                        ▼
                        WSL2 distro "agenthub" (Ubuntu 24.04) on this Windows PC
                          claude · codex · grok · agy   (official CLIs, logged in once)
                          ~/agent-hub/public ──► Tailscale HTTPS ──► private links on the phone
```

- **ductor** (https://github.com/PleasePrompto/ductor, pinned to 0.20.1) runs the official CLIs as subprocesses. It gives each bot its own Telegram token, and syncs `~/.ductor/SHAREDMEMORY.md` into every agent ("tell one, all know"). Files come back to the chat through `<file:/path>` tags.
- Everything agent-related lives inside a **dedicated** WSL distro named `agenthub`. The owner's other distros stay untouched.

## Ground rules

1. **Talk to the owner in Chinese (Mandarin).** Keep messages short. For every HUMAN step, say exactly what to click or type, then wait for "好了" / "done".
2. **Never ask for secrets in chat.** Bot tokens, API keys and passwords go only into `~/agent-hub/secrets.env` inside WSL. `step.ps1 secrets` opens that file in Notepad. Never `cat` it or echo its values. The scripts redact tokens themselves.
3. **Use `scripts\windows\step.ps1` for every action.** Don't hand-build `wsl.exe` command lines with nested quotes.
   - Shorthand used below: `S <step>` means `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\windows\step.ps1 <step>`.
   - In Git Bash, invoke it the same way through `powershell.exe`. Never pass `/home/...` paths straight from Git Bash: MSYS rewrites them.
4. **Long steps** (`root-base`, `user-tools`, `create-distro`) can take 5–15 minutes. Use a 600000 ms timeout, or run them in the background and poll.
5. **Every step is idempotent.** On failure: read the output, fix the cause, re-run **the same step**. Don't skip ahead. `S status` is always safe.
6. **Track progress** in `local\progress.md` (gitignored). Read it before starting so you can resume, for example after a reboot. After each phase, append one line: date, phase, result.
7. **Never run ductor or the agent CLIs as root.** Never remove `allowed_user_ids` or `allowed_group_ids`. Never commit anything under `local\` and never commit secrets.
8. If the owner asks why a step exists, the answer is in this file or in `docs/`.

## Phases

### Phase 0: Preflight (2 min)
`S preflight`. Tell the owner the Windows version, whether WSL is installed, and whether `agenthub` exists.
Requirements: Windows 11 (Windows 10 22H2 with Store WSL also works), about 20 GB free, admin rights for one UAC prompt.

### Phase 1: WSL engine (5 min, may need a reboot)
Skip if preflight shows WSL installed (still run `S wsl-engine` once; it just updates).
`S wsl-engine` → **HUMAN:** click **Yes** on the UAC prompt.
If it exits with code 2 → **HUMAN:** reboot, reopen Claude Code in this folder, and say "继续". Then resume from `local\progress.md`.

### Phase 2: Dedicated distro (5 min)
1. `S create-distro`. This installs Ubuntu 24.04 as `agenthub` and disables WSL idle shutdown in `%USERPROFILE%\.wslconfig`.
2. `S open-terminal` → **HUMAN**, in the new window: choose a Linux username (lowercase, e.g. `peiqing`) and a password they will remember (needed for `sudo`), then type `exit`.
3. `S linux-user`. It must print a non-root user. Don't run any other step against the distro until the human has finished step 2.

### Phase 3: Base system (10 min)
`S sync` (copies this repo to `~/agent-hub/repo` in WSL; re-run it after any repo change), then `S root-base`.
If root-base says systemd is not PID 1, it restarts the distro and retries automatically.

### Phase 4: Agent CLIs + ductor (10 min)
`S user-tools`. This installs Claude Code (native installer), Codex (npm), Grok Build, Antigravity `agy`, and `ductor==0.20.1` (pipx). Then run `S status`.
If one installer fails (for example Grok's), the others still finish. Fix that one (see `docs/troubleshooting.md`) and re-run.

### Phase 5: Logins (HUMAN, 10 min)
`S open-terminal`. The owner runs these **one at a time** in that window. Details and pitfalls are in `docs/logins.md`.

| Agent | Command | Account needed |
|---|---|---|
| Claude Code | `claude auth login` | Claude Pro/Max (`--console` = API billing instead) |
| Codex | `codex login --device-auth` (or plain `codex login`) | ChatGPT plan; device-code login must be enabled in ChatGPT → Settings → Security |
| Grok Build | `grok` → finish the browser login → `/exit` | The X Subscription, Plus ($8/mo) or higher; legacy SuperGrok / X Premium+ also work (or `XAI_API_KEY` in secrets.env) |
| Antigravity | `agy` → "Google OAuth" → paste the code back → `/exit` | any Google account (AI Pro gets higher limits) |
| GitHub (optional) | `gh auth login` | lets agents push code |

Links open in the Windows browser through `wslview`. If one doesn't open, copy the URL by hand.
Afterwards run `S status`. Under "Provider logins", each agent the owner wants must say `authenticated`. Agents they skip can stay disabled.

### Phase 6: Telegram (HUMAN on the phone, 10 min)
Walk the owner through `docs/telegram-setup.md`, one bot at a time:
1. In @BotFather: `/newbot` once per agent (main = Claude, plus codex, grok, gemini/agy, optionally claude2…). For **each** bot: `/setprivacy` → choose it → **Disable**.
2. Create a group. Turn on **Topics** (optional, recommended). Add every bot.
3. Send any message in the group, and send `/start` to each bot in a private chat.
4. Run `S secrets` → Notepad opens → the owner pastes each token next to `MAIN_TOKEN=`, `SUB1_TOKEN=`, … and saves. Don't touch other lines unless asked.

### Phase 7: IDs + config (2 min)
1. `S detect-ids` reads the bots' recent updates and finds the owner's user id and the group id. It also checks privacy mode and membership. Fix anything under "To fix", then re-run.
2. `S gen-config-dry` → show the owner the summary (bots, providers, models), then `S gen-config`.

### Phase 8: Start + always-on (3 min)
1. `S service`. It must end with "ductor is running".
2. `S keepalive` (scheduled task at logon + no sleep on AC). If it says access denied, ask the owner to rerun it from PowerShell opened with "Run as administrator".
3. **HUMAN test:** DM the main bot `/status`. In the group, send `@<main_bot> 你好，介绍一下你自己`. Then @mention each sub-bot once.

### Phase 9: Private links (optional but requested, 10 min)
1. **HUMAN:** create a free Tailscale account. Install the Tailscale app on the phone and log in.
2. `S tailscale-install` → **HUMAN** in the Ubuntu window: `sudo tailscale up --hostname=agenthub`, open the printed link, approve.
3. `S tailscale-serve`. If it prints a link to enable HTTPS / Serve, the owner opens it and enables it. Then re-run.
4. `S gen-config` then `S service`. This teaches every agent to publish pages under `https://agenthub.<tailnet>.ts.net/<folder>/`.

### Phase 10: Hardening (recommended, 2 min)
Explain: the agents run with permission prompts off, so this cuts the distro off from `C:\` and from launching Windows programs. Files still flow through Telegram.
`S harden` → `S gen-config` → `S service`. For maintenance that needs `/mnt/c`, run `S unharden` and later `S harden` again. After hardening, re-sync the repo with `S sync` (it copies through `\\wsl.localhost`, so it still works).

### Phase 11: Acceptance test (HUMAN)
Run the checklist at the end of `docs/daily-usage.md`: long task with progress updates, file in, file out, link, shared memory across bots, delegation between bots, reboot survival. Record the results in `local\progress.md`.

### Optional: root mode
The owner wants agents to be able to use root. `S agent-sudo` gives the Linux user passwordless sudo inside the distro, then `S gen-config` and `S service` tell the agents. Undo with `S agent-sudo-off`.

## Linux server mode (Ubuntu/Debian over SSH)

Use this when you run **on a Linux server** that the owner reaches by SSH, with no screen (e.g. a lab machine). It uses the same scripts, minus everything Windows/WSL (no keep-alive task, no hardening: the server is always on, and linger keeps ductor running after SSH logout). Details for the owner are in `docs/linux-server.md`.

Shorthand: `L <step>` = `bash scripts/linux/step.sh <step>`, run from this repo's folder as the owner's normal user (never root, never with sudo in front).

What changes compared with Windows:
- **No Notepad and no browser on the server.** The owner does logins and secrets in their own SSH terminal (a second SSH window or a tmux pane) and opens login links on their laptop or phone. Tell them exactly what to type.
- **Root steps** print `ACTION FOR YOU` with the command to run, because you can't type a sudo password. After root mode is on, they run without prompts.
- **This server needs its own Telegram bots.** One bot token can only be used by one machine at a time; two machines polling the same token kick each other off (Telegram 409 Conflict). Create new bots (e.g. `peiqing_lab_claude_bot`) and add them to the same group as the home bots.
- Ground rules 1, 2, 5, 6 and 7 still apply. Keep progress notes in `local/progress.md`.

Steps:
1. `L preflight`. Report the OS, the Python version, whether sudo is passwordless, and whether apt exists.
2. **Root mode** (the owner asked for it): **HUMAN** runs `bash scripts/linux/step.sh agent-sudo` in their SSH terminal and enters the sudo password once. After that you can run every root step yourself, and the agents can use sudo.
3. `L root-base`. On a shared server it does not run a full `apt upgrade` unless `FULL_UPGRADE=1`.
4. `L user-tools`, then `L status`. If the system Python is older than 3.11, it installs a private Python 3.12 via uv automatically.
5. **HUMAN logins** in their SSH terminal (see `docs/linux-server.md`): `claude auth login`, `codex login --device-auth`, `grok` (if it can't log in without a local browser, use `XAI_API_KEY` or skip Grok), `agy`, optionally `gh auth login`. Then `L status`.
6. **HUMAN Telegram**: new bots for this server in @BotFather with `/setprivacy` → Disable, added to the existing group. Then a message in the group and `/start` to each new bot.
7. `L secrets` → **HUMAN**: `nano ~/agent-hub/secrets.env` (or `scp` from the laptop) and paste the new tokens.
8. `L detect-ids` → `L gen-config-dry` → `L gen-config`.
9. `L service`. Then have the owner test from Telegram: `/status@<new bot>` and an @mention in the group.
10. Optional private links: `L tailscale-install` → **HUMAN**: `sudo tailscale up --hostname=agenthub-<host>` and open the link → `L tailscale-serve` → `L gen-config` → `L service`.

Changing things later works as on Windows with `L` instead of `S`. `L restart` restarts ductor.

## Changing things later
- Add, remove or rename a bot, or change a model or provider: edit `secrets.env` (`S secrets`), then `S gen-config`, then `S service`.
- Inspect: `S status`, `S logs`. Restart the distro: `S restart-wsl`.
- Upgrades: `/upgrade` in the main bot's chat (ductor). Claude Code updates itself. Codex: `npm i -g @openai/codex@latest` in WSL. agy: `agy update`.
- Problems: `docs/troubleshooting.md`.
