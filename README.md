# clean — Weekly System Cleanup Suite

Automated cleanup and disk-analysis suite for KπX Ubuntu workstation.
Runs every Saturday at 10:00 via systemd timer; sends a Telegram report.

## Architecture

```
clean/
├── auto_clean.sh       # Root automation wrapper: orchestrates, analyzes, notifies
├── clean_all.sh        # Orchestrator: calls all module scripts in order
├── clean_snap.sh       # Module: snap cache cleanup
├── clean_cache.sh      # Module: APT, pip, npm, bun, uv caches
├── clean_vscode.sh     # Module: VSCode VSIX, Electron, logs, CachedData, WebStorage
├── clean_work.sh       # Module: $HOME/Work/ temp files, build artifacts
├── clean_docker.sh     # Module: docker prune (images, containers, volumes)
├── clean_ai.sh         # Module: AI model caches, unused weights
├── install.sh          # Install systemd units + enable timer (sudo required)
├── purge.sh            # Disable timer, remove unit files (sudo required)
├── systemd/
│   ├── clean-system.service   # Source of truth — copy to /etc/systemd/system/
│   └── clean-system.timer     # Source of truth — copy to /etc/systemd/system/
└── logs/               # Legacy log dir — kept for old entries, no longer written
```

## Scheduling

| What | Detail |
|------|--------|
| Unit | `clean-system.timer` |
| Schedule | Every Saturday at 10:00 (`OnCalendar=Sat *-*-* 10:00:00`) |
| Persistent | Yes — catches missed runs if machine was off at 10:00 |
| Installed at | `/etc/systemd/system/` |

## Logging

All output goes to systemd journal. No custom log files.

```bash
# Last 50 lines
make log

# or directly:
journalctl -u clean-system -n 50

# Full history
journalctl -u clean-system

# Since last week
journalctl -u clean-system --since "7 days ago"
```

Retention managed by `systemd-journald` — no manual rotation needed.

## Secrets

`auto_clean.sh` reads `TELEGRAM_UBUNTU_TOKEN` and `CHAT_ID` from the environment.
The service uses `ExecStart=/bin/zsh -l -c '...'` so bw-env injects secrets via the login shell
(`~/.zprofile` → `.kshrc` → `bw-env`). No `.env` file needed at runtime.

If the token is unavailable at runtime (bw session expired), the cleanup still runs — only the
Telegram notification is skipped with a warning in the journal.

## Makefile

```bash
make install   # sudo: install units and enable timer
make purge     # sudo: disable and remove units
make log       # journalctl -u clean-system -n 50
make push      # push to all remotes
```

## Install

```bash
sudo bash install.sh
```

Copies unit files from `systemd/` to `/etc/systemd/system/`, reloads systemd, enables timer.

## Purge (uninstall)

```bash
sudo bash purge.sh
```

Stops timer/service, removes unit files, daemon-reload. Logs preserved in journal.

## Notes

- `Environment=HOME=/home/kpihx` in the service prevents `User=root` from using `/root` as home
- `TOP_ROOT` targets `/var /usr /home /opt` only — avoids full `/` scan and the 3 GB RAM spike
- `Gdrive_X` excluded from all `du` analysis (rclone remote — could scan cloud storage)
- Keep `install.sh`, `purge.sh`, and `systemd/` unit files in sync with any new modules
