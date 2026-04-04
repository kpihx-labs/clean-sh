#!/bin/bash
# auto_clean.sh — Automated weekly cleanup: run all modules, analyze, notify via Telegram.
# Runs as root via systemd (clean-system.service).
# Secrets and config sourced from .env in the same directory.
# To refresh secrets: zsh -l -c 'echo $TELEGRAM_UBUNTU_TOKEN' and 'echo $TELEGRAM_CHAT_ID'

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# ── Load secrets and config ───────────────────────────────────────────────────
if [[ -f "$SCRIPT_DIR/.env" ]]; then
    # shellcheck source=.env.example
    source "$SCRIPT_DIR/.env"
else
    echo "⚠️ [$(date)] $SCRIPT_DIR/.env not found — Telegram notification will be skipped."
fi

# Define USER_HOME explicitly based on the USER variable from .env
# This ensures consistency even when run via sudo, which might change $HOME
USER="${USER:-$(whoami)}" # Get user from .env or current user
USER_HOME="/home/$USER"
export HOME="$USER_HOME" # Export for child scripts

# Build --exclude flags from DU_EXCLUDES (space-separated subdirs of $USER_HOME)
_build_excludes() {
    local base="$USER_HOME"
    local args=()
    for dir in ${DU_EXCLUDES:-}; do
        args+=(--exclude="$base/$dir")
    done
    echo "${args[@]:-}"
}

echo "🚀 [$(date)] Starting Automated Weekly Cleanup (as Root) — HOME=$HOME"

# ── 1. Baseline measurements ──────────────────────────────────────────────────
INITIAL_SPACE_ROOT=$(df / | tail -1 | awk '{print $3}')
INITIAL_SPACE_HOME=$(du -s "$USER_HOME" $(_build_excludes "$USER_HOME") 2>/dev/null | awk '{print $1}' || echo 0)

# ── 2. Run Workspace Scan ────────────────────────────────────────────────
echo "--- Running workspace_scan.sh ---"
# Run as user to ensure git commands work correctly
su - "$USER" -c "$SCRIPT_DIR/workspace_scan.sh -s" > "${SCRIPT_DIR}/workspace_scan.log" 2>&1
WORKSPACE_SCAN_OUTPUT=$(awk '/SUMMARY/{y=1} y' "${SCRIPT_DIR}/workspace_scan.log" | sed -r 's/\x1B\[[0-9;]*[mK]//g')
# If the summary is empty (e.g., no issues found and no explicit summary), capture the last few lines for context.
if [ -z "$WORKSPACE_SCAN_OUTPUT" ]; then
    WORKSPACE_SCAN_OUTPUT=$(tail -n 10 "${SCRIPT_DIR}/workspace_scan.log" | sed -r 's/\x1B\[[0-9;]*[mK]//g')
fi

# ── 3. Run all cleanup modules ────────────────────────────────────────────────
echo "--- Running clean_all.sh ---"
printf "y\ny\ny\ny\ny\ny\ny\ny\ny\ny\ny\ny\ny\ny\ny\ny\ny\ny\ny\ny\n" | "$SCRIPT_DIR/clean_all.sh" -s -y

# ── 4. Post-cleanup analysis ──────────────────────────────────────────────────
echo "--- Post-Cleanup Analysis ---"
FINAL_SPACE_ROOT=$(df / | tail -1 | awk '{print $3}')
FINAL_SPACE_HOME=$(du -s "$USER_HOME" $(_build_excludes "$USER_HOME") 2>/dev/null | awk '{print $1}' || echo 0)

DISK_USAGE=$(df -h / | tail -1 | awk '{print $5}')
DISK_FREE=$(df -h / | tail -1 | awk '{print $4}')

TOP_HOME=$(du -h --max-depth=1 "$USER_HOME" $(_build_excludes "$USER_HOME") 2>/dev/null | sort -hr | head -n 6 | tail -n 5)

# Target known large dirs only — avoids full / scan and the RAM spike it causes
TOP_ROOT=$(du -xh -d 1 /var /usr /home /opt 2>/dev/null | sort -hr | head -n 6 | tail -n 5)

SAVED_KB=$(( (INITIAL_SPACE_ROOT - FINAL_SPACE_ROOT) + (INITIAL_SPACE_HOME - FINAL_SPACE_HOME) ))
SAVED_MB=$(( SAVED_KB / 1024 ))

# ── 5. Telegram notification (best-effort — skipped if token not available) ───
if [[ -n "${TELEGRAM_UBUNTU_TOKEN:-}" ]] && [[ -n "${CHAT_ID:-}" ]]; then
    MESSAGE="🧹 *KpihX Weekly Cleanup Report* 🚀

✅ *Status:* System Optimized!
💾 *Root Usage:* ${DISK_USAGE} (${DISK_FREE} Free)
🧹 *Space Reclaimed:* ${SAVED_MB} MB

🔥 *Top 5 Home Folders:*
\`\`\`
${TOP_HOME}
\`\`\`

📂 *Top 5 System Folders:*
\`\`\`
${TOP_ROOT}
\`\`\`

🔍 *Workspace Scan:*
\`\`\`
${WORKSPACE_SCAN_OUTPUT}
\`\`\`"

    curl -s -X POST "https://api.telegram.org/bot${TELEGRAM_UBUNTU_TOKEN}/sendMessage" \
        -d "chat_id=${CHAT_ID}" \
        -d "text=${MESSAGE}" \
        -d "parse_mode=Markdown"
    echo "✅ [$(date)] Cleanup Finished and Notification Sent."
else
    echo "⚠️ [$(date)] TELEGRAM_UBUNTU_TOKEN or CHAT_ID not set — notification skipped."
    echo "✅ [$(date)] Cleanup Finished."
fi
