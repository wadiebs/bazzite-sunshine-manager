# Bazzite Sunshine Manager

A lightweight tool to import Steam, Heroic (Epic/GOG/Amazon), and Lutris games into [Sunshine](https://github.com/LizardByte/Sunshine).  
It scans local libraries, applies blacklists, fetches cover art (Steam CDN or SteamGridDB), and creates or updates applications through Sunshine's localhost HTTPS API.

this tool is optimized to run under [Bazzite](https://github.com/ublue-os/bazzite).

## ✨ Features
- Import installed Steam games
- Import installed Heroic games (GOG, Epic, Amazon, Standalone)
- Blacklist by AppID or regex
- Cover art via Steam CDN, Heroic cache or SteamGrid
- Close streamed Steam/Heroic processes when a Sunshine session ends

## 🚀 Quick start
Ensure sunshine is enabled
```bash
ujust setup-sunshine
```
Choice enable is not enabled yet

1. Init command
Launch the init script, it will:
- clone the repository into `~/.config/sunshine/helper` and configure ownership and permissions
- create a symbolic link for sunshine-import.sh in `~/.local/bin` for easy further use
- install `sunshine-session-do` and `sunshine-session-undo` in `~/.local/bin`
- add `~/.local/bin` to the systemd user-service environment
- In case it is not the first run, the init command will update the existing files 
```bash
curl -fsSL https://raw.githubusercontent.com/wadiebs/bazzite-sunshine-manager/main/common/init.sh | bash
```

2. Import Script 
To run the import of games to sunshine process:
```bash
sunshine-import
```

If Sunshine's localhost API cannot be reached, the importer attempts recovery
by granting the persistent KDE remote-control authorization with
`flatpak permission-set`, restarting the installed Sunshine user service, and
waiting for the API to return. This permission can be required again after a
newer Bazzite or KDE portal update and applies to both Flatpak and native
Sunshine installations.

Enter your Sunshine Web UI username and password when prompted. For unattended runs,
set `SUNSHINE_USERNAME` and `SUNSHINE_PASSWORD` in the process environment.
You can also pass `--sunshine-user USER` and `--sunshine-password PASSWORD`.
These flags override their corresponding environment variables.

The API must already be running at `https://localhost:47990`. Use
`--sunshine-port PORT` (or `SUNSHINE_PORT`) for a different local port.
Sunshine's self-signed certificate is accepted by default on this localhost-only
connection; `--verify-tls` or `SUNSHINE_VERIFY_TLS=1` enables certificate validation
using the system trust store.

Applications are matched by exact name: existing matches are updated and new names
are created. Other entries, including games now blacklisted or uninstalled, remain
untouched. Duplicate existing names stop the import with an error. Saves take effect
immediately, so `--restart` is optional. It sends `POST /api/restart` after all
saves succeed. If a save or the restart request fails, the command exits nonzero.
Earlier saves remain applied.

The importer no longer reads, backs up, or writes `apps.json`, or changes Sunshine's
global environment (`ENV_PATH_APPEND` is no longer used). Ensure launch commands
are available in the launch environment's `PATH`. The importer checks the running
Flatpak apps for Sunshine and adds `flatpak-spawn --host` to generated commands
for Flatpak Sunshine. Native and Homebrew Sunshine run commands directly on the
host. Steam and Heroic installation types are detected separately.
Cover images are still stored locally;
`--conf-dir` selects their Sunshine directory and must be accessible to Sunshine.
The API contract follows [Sunshine's Web UI handlers](https://github.com/LizardByte/Sunshine/blob/master/src/confighttp.cpp).

### Session cleanup

The importer adds one Sunshine `global_prep_cmd` lifecycle command by default.
It applies to every imported launcher because each generated app sets
`exclude-global-prep-cmd` to `false`. The generated command uses the names
installed in `~/.local/bin`:

```json
"global_prep_cmd": [{
  "do": "sunshine-session-do --all",
  "undo": "sunshine-session-undo --all --keep-steam-client --include-heroic-runners --force --timeout 3",
  "elevated": false
}]
```

The command runs without elevated privileges because it only signals processes
owned by the Sunshine user. When Sunshine runs as a Flatpak, the importer prefixes
the global commands with `flatpak-spawn --host`.

The installer persists `~/.local/bin` in the systemd user-manager `PATH` and applies
it to services started after installation. When the importer changes the global
commands, it restarts Sunshine so the configuration is applied.

Cleanup sends `SIGTERM`, waits three seconds, then uses `SIGKILL` for survivors.
Steam cleanup preserves the client and targets processes with nonzero Steam game
identifiers. Session logs are stored under
`${XDG_STATE_HOME:-$HOME/.local/state}/bazzite-sunshine-manager/session.log`.

Configure the feature with:

```bash
SUNSHINE_SESSION_CLEANUP=0       # remove this importer's global cleanup command
SUNSHINE_CLEANUP_FORCE=0         # do not escalate to SIGKILL
SUNSHINE_CLEANUP_TIMEOUT=5       # TERM grace period in seconds
```

The equivalent wrapper switches are `--cleanup` and `--no-cleanup`. Existing
user-defined global prep commands are preserved. On the next import, commands
created by earlier versions in individual app `prep-cmd` entries are removed.

To run it with steamgrid enabled and restart sunshine service after import:
```bash
sunshine-import --sgdb-key "YOUR_STEAMGRID_API" --restart
```

