#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  Odysseus Desktop — Installer
#  Clones the latest Odysseus, creates a sandboxed venv,
#  installs dependencies, and registers a .desktop entry
#  so the app shows up in your application launcher.
#
#  Usage:
#      ./install.sh                        # defaults to ~/.local/share/odysseus
#      ./install.sh --dir /opt/odysseus    # custom install dir
#      ./install.sh --port 7001            # custom port
#      ./install.sh --uninstall            # remove everything
# ─────────────────────────────────────────────────────────────
set -euo pipefail

# ── Defaults ────────────────────────────────────────────────
INSTALL_DIR="${HOME}/.local/share/odysseus"
PORT=7000
UPSTREAM="https://github.com/pewdiepie-archdaemon/odysseus.git"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
UNINSTALL=false

# ── Parse args ──────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dir)       INSTALL_DIR="$2"; shift 2 ;;
        --port)      PORT="$2"; shift 2 ;;
        --uninstall) UNINSTALL=true; shift ;;
        -h|--help)
            echo "Usage: $0 [--dir DIR] [--port PORT] [--uninstall]"
            exit 0 ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
done

DESKTOP_FILE="$HOME/.local/share/applications/odysseus.desktop"

# ── Uninstall ───────────────────────────────────────────────
if $UNINSTALL; then
    echo "╔══════════════════════════════════════════╗"
    echo "║       Odysseus Desktop — Uninstall       ║"
    echo "╚══════════════════════════════════════════╝"
    echo
    read -rp "Remove $INSTALL_DIR and desktop entry? [y/N] " confirm
    if [[ "${confirm,,}" == "y" ]]; then
        rm -f  "$DESKTOP_FILE"
        rm -rf "$INSTALL_DIR"
        update-desktop-database "$HOME/.local/share/applications/" 2>/dev/null || true
        echo "✓ Uninstalled."
    else
        echo "Cancelled."
    fi
    exit 0
fi

# ── Banner ──────────────────────────────────────────────────
echo "╔══════════════════════════════════════════╗"
echo "║       Odysseus Desktop — Installer       ║"
echo "╚══════════════════════════════════════════╝"
echo
echo "  Install dir : $INSTALL_DIR"
echo "  Port        : $PORT"
echo "  Upstream    : $UPSTREAM"
echo

# ── Prerequisites ───────────────────────────────────────────
missing=()
for cmd in python3 pip git curl librewolf; do
    if ! command -v "$cmd" &>/dev/null; then
        # pip might be bundled as python3 -m pip
        if [[ "$cmd" == "pip" ]] && python3 -m pip --version &>/dev/null; then
            continue
        fi
        missing+=("$cmd")
    fi
done
if (( ${#missing[@]} )); then
    echo "ERROR: Missing required commands: ${missing[*]}"
    echo "       Install them with your package manager and re-run."
    exit 1
fi

PYTHON_VER=$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')
PYTHON_MAJOR=$(echo "$PYTHON_VER" | cut -d. -f1)
PYTHON_MINOR=$(echo "$PYTHON_VER" | cut -d. -f2)
if (( PYTHON_MAJOR < 3 || (PYTHON_MAJOR == 3 && PYTHON_MINOR < 11) )); then
    echo "ERROR: Python 3.11+ required (found $PYTHON_VER)"
    exit 1
fi
echo "✓ Prerequisites OK  (Python $PYTHON_VER)"

# ── Clone or update Odysseus ────────────────────────────────
if [[ -d "$INSTALL_DIR/.git" ]]; then
    echo "→ Odysseus directory exists — pulling latest…"
    git -C "$INSTALL_DIR" pull --ff-only origin main 2>/dev/null \
        || git -C "$INSTALL_DIR" pull --ff-only 2>/dev/null \
        || echo "  (pull skipped — may have local changes)"
else
    echo "→ Cloning Odysseus…"
    git clone "$UPSTREAM" "$INSTALL_DIR"
fi
echo "✓ Source ready"

# ── Copy packaging files ───────────────────────────────────
cp "$SCRIPT_DIR/odysseus-launch.sh" "$INSTALL_DIR/odysseus-launch.sh"
chmod +x "$INSTALL_DIR/odysseus-launch.sh"
echo "✓ Launcher installed"

# ── Virtual environment ────────────────────────────────────
if [[ ! -f "$INSTALL_DIR/venv/bin/python" ]]; then
    echo "→ Creating virtual environment…"
    python3 -m venv "$INSTALL_DIR/venv"
fi
echo "→ Installing dependencies (this may take a minute)…"
"$INSTALL_DIR/venv/bin/pip" install -q -r "$INSTALL_DIR/requirements.txt"
echo "✓ Dependencies installed"

# ── Setup ───────────────────────────────────────────────────
echo "→ Running first-time setup…"
cd "$INSTALL_DIR"
ODYSSEUS_SKIP_RUN_HINT=1 \
    "$INSTALL_DIR/venv/bin/python" setup.py
echo "✓ Setup complete"

# ── Icon ────────────────────────────────────────────────────
ICON_PATH="$INSTALL_DIR/odysseus-icon.png"
if [[ ! -f "$ICON_PATH" ]]; then
    echo "→ Generating application icon…"
    if [[ -f "$INSTALL_DIR/docs/odysseus.jpg" ]]; then
        "$INSTALL_DIR/venv/bin/python" -c "
from PIL import Image
img = Image.open('$INSTALL_DIR/docs/odysseus.jpg')
img = img.resize((256, 256), Image.LANCZOS)
img.save('$ICON_PATH')
" 2>/dev/null && echo "✓ Icon created" \
              || echo "  (icon generation skipped — Pillow may be missing)"
    fi
fi

# ── .desktop entry ──────────────────────────────────────────
mkdir -p "$(dirname "$DESKTOP_FILE")"
cat > "$DESKTOP_FILE" <<DESKTOP
[Desktop Entry]
Name=Odysseus
Comment=Self-hosted AI Workspace
Exec=env ODYSSEUS_PORT=$PORT $INSTALL_DIR/odysseus-launch.sh
Icon=$ICON_PATH
Terminal=false
Type=Application
Categories=Network;WebBrowser;Utility;Science;
StartupNotify=true
StartupWMClass=librewolf
Keywords=AI;Chat;LLM;Research;
DESKTOP
chmod +x "$DESKTOP_FILE"
update-desktop-database "$HOME/.local/share/applications/" 2>/dev/null || true
echo "✓ Desktop entry created"

# ── Done ────────────────────────────────────────────────────
echo
echo "╔══════════════════════════════════════════╗"
echo "║            Installation complete!         ║"
echo "╠══════════════════════════════════════════╣"
echo "║                                          ║"
echo "║  Launch from your app menu: 'Odysseus'   ║"
echo "║  Or run:                                 ║"
echo "║    $INSTALL_DIR/odysseus-launch.sh"
echo "║                                          ║"
echo "║  Server will run at:                     ║"
echo "║    http://127.0.0.1:$PORT"
echo "║                                          ║"
echo "║  Auto-updates are ON — the launcher      ║"
echo "║  pulls upstream changes on each start.   ║"
echo "║  Your data (data/) is never touched.     ║"
echo "║                                          ║"
echo "║  To uninstall:                           ║"
echo "║    ./install.sh --uninstall              ║"
echo "║                                          ║"
echo "╚══════════════════════════════════════════╝"
echo
