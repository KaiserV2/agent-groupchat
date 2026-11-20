#!/usr/bin/env python3
"""Find your Telegram user ID and group ID using the bot tokens in ~/agent-hub/secrets.env.

Before running (see docs/telegram-setup.md):
  1. Each bot: @BotFather -> /setprivacy -> Disable  (or make the bot a group admin).
  2. Enable Topics in the group (optional) BEFORE sending the test message below.
  3. Add every bot to the group, send any message in the group,
     and send /start to each bot in a private chat.

Run it while ductor is NOT running: Telegram allows only one reader of a bot's updates.
By default the updates it reads are then acknowledged, so ductor won't reply to them later.
Tokens are never printed.
"""

from __future__ import annotations

import argparse
import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

from hubenv import DETECTED, bot_specs, load_env, parse_id_list, validate_specs, write_private_json

API = "https://api.telegram.org/bot{token}/{method}"


class TelegramError(Exception):
    def __init__(self, code: int | None, description: str, parameters: dict | None = None):
        super().__init__(description)
        self.code = code
        self.description = description
        self.parameters = parameters or {}


def call(token: str, method: str, **params: object) -> object:
    body = urllib.parse.urlencode(
        {k: json.dumps(v) if isinstance(v, (list, dict)) else v for k, v in params.items()}
    ).encode()
    req = urllib.request.Request(API.format(token=token, method=method), data=body)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            payload = json.load(resp)
    except urllib.error.HTTPError as exc:  # Telegram returns JSON bodies on 4xx
        try:
            payload = json.load(exc)
        except Exception:
            payload = {"ok": False, "error_code": exc.code, "description": f"HTTP {exc.code}"}
    except urllib.error.URLError as exc:
        raise SystemExit(f"Network error talking to api.telegram.org: {exc.reason}") from None
    if not payload.get("ok"):
        raise TelegramError(payload.get("error_code"), payload.get("description", "unknown error"),
                            payload.get("parameters"))
    return payload["result"]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--user-id", type=int, help="force this Telegram user id")
    ap.add_argument("--group-id", type=int, help="force this group id (-100...)")
    ap.add_argument("--no-ack", action="store_true", help="do not acknowledge the updates that were read")
    args = ap.parse_args()

    env = load_env()
    specs = bot_specs(env)
    errors = validate_specs(specs)
    if errors:
        print("Fix these lines in ~/agent-hub/secrets.env first:")
        for e in errors:
            print(f"  - {e}")
        return 2

    problems: list[str] = []
    bots: dict[str, dict] = {}
    users: dict[int, str] = {}
    chats: dict[int, dict] = {}
    migrations: dict[int, int] = {}

    for s in specs:
        try:
            me = call(s.token, "getMe")
        except TelegramError as e:
            problems.append(f"{s.label}: getMe failed ({e.description}). Is the token correct and not revoked?")
            continue
        bots[s.label] = {
            "id": me["id"],
            "username": me.get("username"),
            "name": me.get("first_name"),
            "can_read_all_group_messages": bool(me.get("can_read_all_group_messages")),
        }
        try:
            hook = call(s.token, "getWebhookInfo")
            if hook.get("url"):
                problems.append(f"{s.label}: a webhook is set on this bot; ductor uses polling. "
                                "Delete it in @BotFather or ask Claude Code to call deleteWebhook.")
        except TelegramError:
            pass
        try:
            updates = call(s.token, "getUpdates", timeout=0, limit=100)
        except TelegramError as e:
            if e.code == 409:
                problems.append(f"{s.label}: another program is reading this bot's updates "
                                "(is ductor already running?). Stop it: systemctl --user stop ductor")
                continue
            problems.append(f"{s.label}: getUpdates failed ({e.description})")
            continue
        for upd in updates:
            for key in ("message", "edited_message", "my_chat_member", "chat_member"):
                msg = upd.get(key)
                if not msg:
                    continue
                chat = msg.get("chat") or {}
                if chat:
                    chats.setdefault(chat["id"], {
                        "type": chat.get("type"),
                        "title": chat.get("title") or chat.get("username") or chat.get("first_name"),
                    })
                sender = msg.get("from") or {}
                if sender and not sender.get("is_bot"):
                    users[sender["id"]] = sender.get("username") or sender.get("first_name") or str(sender["id"])
                if key == "message" and msg.get("migrate_to_chat_id"):
                    migrations[chat["id"]] = msg["migrate_to_chat_id"]
        if updates and not args.no_ack:
            call(s.token, "getUpdates", offset=updates[-1]["update_id"] + 1, timeout=0, limit=1)

    # ---- who is the owner? ---------------------------------------------------------------
    user_id = args.user_id or (parse_id_list(env.get("TG_USER_ID", "")) or [None])[0]
    if user_id is None:
        if len(users) == 1:
            user_id = next(iter(users))
        elif len(users) > 1:
            listing = ", ".join(f"{uid} ({name})" for uid, name in users.items())
            problems.append(f"Several people messaged the bots: {listing}. Put yours in TG_USER_ID.")
        else:
            problems.append("No private message found. Send /start to the main bot in a private chat, then re-run.")

    # ---- which group? --------------------------------------------------------------------
    group_ids = [migrations.get(cid, cid) for cid, c in chats.items() if c["type"] in ("group", "supergroup")]
    group_ids = list(dict.fromkeys(group_ids))
    forced = args.group_id or (parse_id_list(env.get("TG_GROUP_ID", "")) or [None])[0]
    group_id = forced
    if group_id is None:
        supergroups = [g for g in group_ids if str(g).startswith("-100")]
        candidates = supergroups or group_ids
        if len(candidates) == 1:
            group_id = candidates[0]
        elif len(candidates) > 1:
            listing = ", ".join(f"{g} ({chats.get(g, {}).get('title', '?')})" for g in candidates)
            problems.append(f"Several groups found: {listing}. Put the right one in TG_GROUP_ID.")
        else:
            problems.append("No group message found. Add the bots to the group, send a message there, then re-run.")

    # ---- verify bot membership / privacy in that group --------------------------------------
    group_info: dict = {}
    if group_id is not None and specs and "main" in bots:
        main_token = specs[0].token
        for attempt in range(2):
            try:
                chat = call(main_token, "getChat", chat_id=group_id)
                group_info = {"title": chat.get("title"), "type": chat.get("type"),
                              "is_forum": bool(chat.get("is_forum"))}
                break
            except TelegramError as e:
                new_id = e.parameters.get("migrate_to_chat_id")
                if new_id and attempt == 0:
                    group_id = new_id
                    continue
                problems.append(f"main bot cannot see group {group_id}: {e.description}")
                break
        for s in specs:
            b = bots.get(s.label)
            if not b:
                continue
            try:
                member = call(s.token, "getChatMember", chat_id=group_id, user_id=b["id"])
                status = member.get("status")
            except TelegramError as e:
                status = f"error: {e.description}"
            b["group_status"] = status
            if status in ("left", "kicked") or str(status).startswith("error"):
                problems.append(f"{s.label} (@{b['username']}) is not in the group ({status}). Add it.")
            elif status != "administrator" and not b["can_read_all_group_messages"]:
                problems.append(f"{s.label} (@{b['username']}): privacy mode is ON and it is not an admin, so it "
                                "won't see @mentions. @BotFather -> /setprivacy -> Disable, then remove and re-add it.")

    # ---- report ------------------------------------------------------------------------------
    print("\nBots")
    for label, b in bots.items():
        privacy = "off" if b["can_read_all_group_messages"] else "ON"
        print(f"  {label:<10} @{b['username']:<28} privacy:{privacy:<3}  in group: {b.get('group_status', '-')}")
    print(f"\nYour Telegram user id : {user_id if user_id is not None else '(not found)'}")
    if group_id is not None:
        title = group_info.get("title") or chats.get(group_id, {}).get("title") or "?"
        forum = "yes" if group_info.get("is_forum") else "no"
        print(f"Group                 : {group_id}  \"{title}\"  topics: {forum}")
    else:
        print("Group                 : (not found)")

    write_private_json(DETECTED, {
        "user_id": user_id,
        "group_id": group_id,
        "group": group_info,
        "bots": {k: {"username": v["username"], "id": v["id"]} for k, v in bots.items()},
        "detected_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
    })
    print(f"\nSaved to {DETECTED}")

    if problems:
        print("\nTo fix:")
        for p in problems:
            print(f"  - {p}")
    return 0 if (user_id is not None and group_id is not None and not problems) else 1


if __name__ == "__main__":
    sys.exit(main())
