# telegram-agent-bridge Setup

Setup script and reference instructions for cloning and configuring
[`telegram-agent-bridge`](https://github.com/mohameds-dev/telegram-agent-bridge)
next to this repository, registering its `~/.bashrc` auto-start entry, and
setting up the Telegram bot + Topic-enabled group.

> **Public Repo Safety:** Never put `.env`, `TG_BOT_TOKEN`, `TG_ALLOWED_USER_ID`,
> or `TG_ALLOWED_CHAT_ID` into this repository. Keep all credentials strictly
> in your local `telegram-agent-bridge/.env` (which is gitignored there).

## Prerequisites

- `git` (available via `../tools-setup/install-git.sh`)
- [`uv`](https://docs.astral.sh/uv/) (`curl -LsSf https://astral.sh/uv/install.sh | sh`)
- `agy` CLI on `PATH`
- `flock` (from `util-linux`, preinstalled on Linux Mint / Ubuntu)

## 1. Clone, Sync, and Register `~/.bashrc`

Run:

```bash
cd telegram-agent-bridge
./setup.sh
```

What `./setup.sh` does:
1. Clones `git@github.com:mohameds-dev/telegram-agent-bridge.git` into the sibling
   folder `../telegram-agent-bridge` (or skips cloning if it already exists).
   - Override URL with `TG_BRIDGE_REPO_URL=https://github.com/mohameds-dev/telegram-agent-bridge.git`
     if you prefer HTTPS over SSH.
2. Runs `uv sync` inside that cloned repo.
3. Resolves the exact path to `start-bridge.sh` and idempotently appends this
   line to `~/.bashrc`:
   ```bash
   [ -x /path/to/your/projects/telegram-agent-bridge/start-bridge.sh ] && /path/to/your/projects/telegram-agent-bridge/start-bridge.sh
   ```

If you only want the exact line printed so you can paste it into `~/.bashrc`
yourself:

```bash
./setup.sh --print-only
```

Notes on `start-bridge.sh`:
- Uses `flock` so opening multiple terminals only ever runs **one** bridge process.
- Exits silently with status `0` if `.env` is missing, `uv` is missing, or the
  bridge is already running.
- If you prefer `systemd --user` instead of `~/.bashrc`, see `README.md` inside
  the cloned `telegram-agent-bridge` repo.

## 2. Telegram Setup (Credentials, Group, Topics, Admin)

Follow these steps in Telegram before starting the bridge:

### Step A — Create the Bot (`TG_BOT_TOKEN`)

1. Open `@BotFather` in Telegram and send `/newbot`.
2. Choose a display name (e.g., `My Dev Bridge`) and a username ending in `bot`
   (e.g., `my_dev_bridge_bot`).
3. Copy the HTTP API token BotFather gives you — this is your **`TG_BOT_TOKEN`**.
4. *(Recommended)* In `@BotFather`:
   - Send `/setprivacy` -> select your bot -> **Disable** (so the bot can read
     plain steering messages in group topics even without `@mention` or admin quirks).
   - Send `/setcommands` -> select your bot -> paste:
     ```text
     help - Show all commands
     menu - Open General command button panel
     ping - Check bridge and topic status
     projects - List available projects
     new - Create a topic and bind an agent
     bind - Bind current topic to a project
     agents - List active agent topics
     model - View or set model for this topic
     clear - Wipe this topic context and start fresh
     handoff - Condense context and continue fresh
     btw - Ask a read-only side question
     stop - Interrupt active run(s)
     discard - Clear queued tasks in this topic
     deactivate - Stop, unbind, and close topic(s)
     unbind - Unbind this idle topic
     restart_bridge - Restart the bridge process
     ```

### Step B — Get Your Numeric User ID (`TG_ALLOWED_USER_ID`)

The bridge rejects every message from any Telegram user other than `TG_ALLOWED_USER_ID`.

1. Message `@userinfobot` (or `@RawDataBot`) in Telegram.
2. Copy your numeric **`Id`** (an integer like `987654321`) — this is your
   **`TG_ALLOWED_USER_ID`**.

### Step C — Create a Topic-Enabled Group & Promote the Bot

1. Create a new Telegram **Group** (e.g., `Dev Agents`) and add your new bot to it.
   *(Telegram may require adding a bot or contact when creating a group; you can
   keep just yourself and the bot in it.)*
2. Enable **Topics** (turns the group into a Forum Supergroup):
   - Open the group -> tap the group name -> **Edit** (pencil icon) ->
     enable **Topics** -> Save.
3. Promote the bot to **Administrator**:
   - Open Group Info -> **Edit** -> **Administrators** -> **Add Admin** ->
     select your bot.
   - Make sure **Manage Topics** is enabled (required for `/new` to create
     topics and `/deactivate` to close them).
   - Keep **Delete Messages** / standard admin defaults as desired.

## 3. Configure Local `.env` and Verify

Inside the cloned `telegram-agent-bridge` directory:

```bash
cd ../telegram-agent-bridge   # or the resolved path printed by setup.sh
cp .env.example .env
chmod 600 .env
```

Edit `.env` locally (never commit this file):

```dotenv
TG_BOT_TOKEN="your-botfather-token"
TG_ALLOWED_USER_ID="your-numeric-user-id"
# Optional: lock the bot to your single group chat ID (filled in Step 4)
# TG_ALLOWED_CHAT_ID="-1001234567890"
# Optional overrides:
# PROJECTS_ROOT="/home/your-user/projects"
# AGY_DEFAULT_MODEL="your-default-model"
```

Run the built-in health check:

```bash
uv run tg-bridge --check
```

Confirm it prints your bot username, your `TG_ALLOWED_USER_ID`, a found `agy`
binary, and your discovered projects count.

## 4. Lock to Your Group (`TG_ALLOWED_CHAT_ID`) & First Run

1. Start the bridge (or open a new terminal so `~/.bashrc` triggers `start-bridge.sh`):
   ```bash
   ./start-bridge.sh
   ```
2. In your Telegram group's **General** topic, send:
   ```text
   /ping
   ```
3. Verify the reply shows `topics=enabled` and copy the `chat_id` value (a
   negative supergroup ID starting with `-100...`).
4. Add `TG_ALLOWED_CHAT_ID="-100..."` to your local `.env`, then restart the
   bridge from Telegram with `/restart_bridge` (or `./restart-bridge.sh`).
5. Send `/projects` to verify project discovery, then `/new <project> [name]`
   to spin up your first dedicated agent topic.

## Tests

```bash
./tests/test-setup.sh
```
