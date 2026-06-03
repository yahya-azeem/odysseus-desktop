# Odysseus Desktop

A lightweight Linux packaging layer for [Odysseus](https://github.com/pewdiepie-archdaemon/odysseus) — the self-hosted AI workspace.

This repo does **not** bundle Odysseus source code. It dynamically clones the latest upstream version at install time and at every launch (auto-update).

## What You Get

- **App-menu entry** — Odysseus shows up in your desktop app launcher like any installed application
- **Sandboxed runtime** — runs inside a Python venv, nothing touches your system packages
- **Auto-shutdown** — closing the browser window automatically stops the server
- **Duplicate detection** — clicking the app while it's already running just opens the page, no duplicate servers
- **Auto-update** — on each launch, pulls the latest code from upstream; your local data (`data/`) is never touched
- **Desktop notifications** — update progress and errors shown via `notify-send`

## Requirements

| Dependency | Why |
|---|---|
| Python 3.11+ | Odysseus runtime |
| LibreWolf | Dedicated browser window |
| git | Clone + auto-update |
| curl | Health checks |

## Install

```bash
git clone https://github.com/yahya-azeem/odysseus-desktop.git
cd odysseus-desktop
./install.sh
```

### Options

```bash
./install.sh --dir ~/my-odysseus   # custom install directory
./install.sh --port 7001           # custom port
./install.sh --uninstall           # remove everything
```

## Usage

**From the app menu:** search for "Odysseus" and click it.

**From terminal:**
```bash
~/.local/share/odysseus/odysseus-launch.sh
```

### How It Works

1. Launcher checks if the server is already running → if yes, opens the browser and exits
2. Checks upstream for new commits → pulls changes (fast-forward only, safe for your data)
3. Starts uvicorn inside the venv
4. Opens a **dedicated** LibreWolf window (separate profile)
5. When you close that window → server shuts down automatically

### Data Safety

All your data lives in `data/` inside the install directory:
- Chat sessions, database (`app.db`)
- Uploaded files
- Auth credentials
- Settings

This directory is **gitignored** — `git pull` never touches it. Auto-updates only affect the application code.

## Releases

GitHub Actions builds a ready-to-extract tarball on every push:

```bash
# Download a release
tar xzf odysseus-desktop-*.tar.gz
cd odysseus-desktop
./install.sh
```

## Uninstall

```bash
cd odysseus-desktop
./install.sh --uninstall
```

Or manually:
```bash
rm -rf ~/.local/share/odysseus
rm -f  ~/.local/share/applications/odysseus.desktop
```

## License

MIT — same as Odysseus.
