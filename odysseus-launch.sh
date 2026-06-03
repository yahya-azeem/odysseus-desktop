#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  Odysseus Desktop Launcher
#  • Detects if the server is already running → opens browser only
#  • Auto-updates from upstream (data/ is safe — gitignored)
#  • Starts uvicorn inside the project venv (sandboxed)
#  • Opens a dedicated LibreWolf window
#  • When that window is closed the server shuts down automatically
# ─────────────────────────────────────────────────────────────
set -euo pipefail

# ── Paths ───────────────────────────────────────────────────
APP_DIR="$(cd "$(dirname "$0")" && pwd)"
VENV_DIR="$APP_DIR/venv"
PORT="${ODYSSEUS_PORT:-7000}"
HOST="127.0.0.1"
URL="http://$HOST:$PORT"
PID_FILE="$APP_DIR/data/.odysseus.pid"
BROWSER_PROFILE="$APP_DIR/data/.librewolf-profile"
LOG_DIR="$APP_DIR/logs"
LOG_FILE="$LOG_DIR/launcher.log"
UPDATE_STAMP="$APP_DIR/data/.last-update-check"
UPDATE_INTERVAL=3600   # seconds between update checks (1 hour)

mkdir -p "$APP_DIR/data" "$LOG_DIR" "$BROWSER_PROFILE"

# ── Logging ─────────────────────────────────────────────────
# When launched from a .desktop entry there is no terminal, so
# tee everything into a log file while still printing to stdout
# in case someone runs this manually.
exec > >(tee -a "$LOG_FILE") 2>&1

log()    { echo "[Odysseus $(date '+%H:%M:%S')] $*"; }
notify() {
    log "$*"
    command -v notify-send &>/dev/null && \
        notify-send -a "Odysseus" -i "$APP_DIR/odysseus-icon.png" "Odysseus" "$*" 2>/dev/null || true
}

# ── Duplicate detection ─────────────────────────────────────
server_is_running() {
    if [[ -f "$PID_FILE" ]]; then
        local pid
        pid=$(<"$PID_FILE")
        if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
            return 0
        fi
        rm -f "$PID_FILE"
    fi
    # Fallback: check if anything is listening on the port
    if ss -tlnp 2>/dev/null | grep -q ":${PORT} "; then
        return 0
    fi
    return 1
}

if server_is_running; then
    log "Server already running — opening browser only."
    librewolf "$URL" 2>/dev/null &
    exit 0
fi

# ── Cleanup on exit ─────────────────────────────────────────
cleanup() {
    if [[ -f "$PID_FILE" ]]; then
        local pid
        pid=$(<"$PID_FILE" 2>/dev/null || echo "")
        if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
            log "Stopping server (PID $pid)…"
            kill "$pid" 2>/dev/null || true
            # Give it a moment to shut down gracefully
            for _ in $(seq 1 5); do
                kill -0 "$pid" 2>/dev/null || break
                sleep 0.5
            done
            kill -9 "$pid" 2>/dev/null || true
        fi
        rm -f "$PID_FILE"
    fi
    log "Shutdown complete."
}
trap cleanup EXIT INT TERM

# ── Preflight checks ───────────────────────────────────────
if [[ ! -f "$VENV_DIR/bin/python" ]]; then
    notify "Virtual environment not found. Run install.sh first."
    exit 1
fi
if ! command -v librewolf &>/dev/null; then
    notify "LibreWolf not found. Install it or set BROWSER in your env."
    exit 1
fi

# ── Auto-update ─────────────────────────────────────────────
auto_update() {
    cd "$APP_DIR"

    # Throttle: skip if we checked recently
    if [[ -f "$UPDATE_STAMP" ]]; then
        local last now
        last=$(<"$UPDATE_STAMP")
        now=$(date +%s)
        if (( now - last < UPDATE_INTERVAL )); then
            log "Skipping update check (last check < ${UPDATE_INTERVAL}s ago)."
            return 0
        fi
    fi

    # Make sure the upstream remote exists
    if ! git remote get-url upstream &>/dev/null; then
        local origin_url
        origin_url=$(git remote get-url origin 2>/dev/null || echo "")
        if [[ "$origin_url" == *"pewdiepie-archdaemon/odysseus"* ]]; then
            # origin IS upstream — nothing to add
            :
        else
            git remote add upstream "https://github.com/pewdiepie-archdaemon/odysseus.git" 2>/dev/null || true
        fi
    fi

    # Determine which remote holds the upstream code
    local remote="origin"
    if git remote get-url upstream &>/dev/null; then
        remote="upstream"
    fi

    log "Checking for updates (remote: $remote)…"
    if ! git fetch "$remote" 2>/dev/null; then
        log "Fetch failed (offline?) — skipping update."
        date +%s > "$UPDATE_STAMP"
        return 0
    fi

    # Detect default branch name
    local branch
    branch=$(git rev-parse --abbrev-ref "${remote}/HEAD" 2>/dev/null | sed "s|^${remote}/||" || echo "")
    [[ -z "$branch" ]] && branch="main"

    local LOCAL REMOTE_REV
    LOCAL=$(git rev-parse HEAD 2>/dev/null || echo "")
    REMOTE_REV=$(git rev-parse "${remote}/${branch}" 2>/dev/null || echo "")

    if [[ -z "$REMOTE_REV" || "$LOCAL" == "$REMOTE_REV" ]]; then
        log "Already up to date."
        date +%s > "$UPDATE_STAMP"
        return 0
    fi

    notify "Update available — pulling changes…"

    # Snapshot requirements to detect changes
    local old_reqs=""
    [[ -f requirements.txt ]] && old_reqs=$(md5sum requirements.txt | cut -d' ' -f1)

    if git pull --ff-only "$remote" "$branch" 2>/dev/null; then
        log "Code updated successfully."

        # Re-install deps if requirements.txt changed
        local new_reqs=""
        [[ -f requirements.txt ]] && new_reqs=$(md5sum requirements.txt | cut -d' ' -f1)
        if [[ "$old_reqs" != "$new_reqs" ]]; then
            log "requirements.txt changed — reinstalling dependencies…"
            "$VENV_DIR/bin/pip" install -q -r requirements.txt 2>&1 | tail -5 || true
        fi

        # Re-run setup (safe — skips what already exists)
        ODYSSEUS_SKIP_ADMIN_PROMPT=1 ODYSSEUS_SKIP_RUN_HINT=1 \
            "$VENV_DIR/bin/python" setup.py 2>/dev/null || true

        notify "Update complete."
    else
        log "Fast-forward merge failed (local divergence). Skipping auto-update."
        log "To update manually:  cd $APP_DIR && git pull"
    fi

    date +%s > "$UPDATE_STAMP"
}

auto_update

# ── Start server ────────────────────────────────────────────
cd "$APP_DIR"
log "Starting uvicorn on $URL …"
"$VENV_DIR/bin/python" -m uvicorn app:app \
    --host "$HOST" --port "$PORT" \
    >> "$LOG_DIR/uvicorn.log" 2>&1 &
SERVER_PID=$!
echo "$SERVER_PID" > "$PID_FILE"
log "Server PID: $SERVER_PID"

# ── Wait for health ────────────────────────────────────────
log "Waiting for server to become healthy…"
healthy=false
for i in $(seq 1 45); do
    if curl -sf -o /dev/null "$URL/api/health" 2>/dev/null; then
        healthy=true
        break
    fi
    if ! kill -0 "$SERVER_PID" 2>/dev/null; then
        notify "Server process crashed on startup. Check logs/uvicorn.log"
        exit 1
    fi
    sleep 1
done
if ! $healthy; then
    notify "Server did not respond within 45 s. Check logs/uvicorn.log"
    exit 1
fi
log "Server is healthy."

# ── Open LibreWolf in a dedicated instance ──────────────────
# --new-instance + --profile gives us a trackable PID.
# When the user closes this window the process exits and the
# launcher tears down the server via the EXIT trap.
notify "Opening Odysseus…"
librewolf --new-instance --profile "$BROWSER_PROFILE" "$URL" &
BROWSER_PID=$!
log "LibreWolf PID: $BROWSER_PID"

# ── Wait for the browser to close ──────────────────────────
wait "$BROWSER_PID" 2>/dev/null || true
log "Browser window closed."
# EXIT trap fires → cleanup() kills the server
