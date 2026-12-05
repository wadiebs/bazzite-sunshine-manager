#!/usr/bin/env bash
# Sunshine undo command: close processes belonging to the selected launcher family.

set -uo pipefail

steam=0
heroic=0
keep_steam_client=0
include_heroic_runners=0
force=0
timeout="${SUNSHINE_CLEANUP_TIMEOUT:-3}"

usage() {
  cat <<'EOF'
Usage: sunshine-session-undo (--steam | --heroic | --all) [options]

Selectors:
  --steam                    Clean up Steam games/processes
  --heroic                   Clean up Heroic and its processes
  --all                      Select both Steam and Heroic

Options:
  --keep-steam-client        Keep the Steam client running
  --include-heroic-runners   Include Heroic child game runners
  --force                    SIGKILL survivors after the TERM timeout
  --timeout SEC              TERM grace period (default: 3)
EOF
}

while (($#)); do
  case "$1" in
    --steam) steam=1; shift ;;
    --heroic) heroic=1; shift ;;
    --all) steam=1; heroic=1; shift ;;
    --keep-steam-client) keep_steam_client=1; shift ;;
    --include-heroic-runners) include_heroic_runners=1; shift ;;
    --force) force=1; shift ;;
    --timeout)
      (($# >= 2)) || { printf '%s\n' '--timeout requires a value.' >&2; exit 2; }
      timeout="$2"
      shift 2
      ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

if (( ! steam && ! heroic )); then
  printf 'Select --steam, --heroic, or --all.\n' >&2
  exit 2
fi
if [[ ! "$timeout" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
  printf 'Invalid timeout: %s\n' "$timeout" >&2
  exit 2
fi
if (( keep_steam_client && ! steam )); then
  printf '%s\n' '--keep-steam-client requires --steam or --all.' >&2
  exit 2
fi
if (( include_heroic_runners && ! heroic )); then
  printf '%s\n' '--include-heroic-runners requires --heroic or --all.' >&2
  exit 2
fi

script_path="$(realpath -- "${BASH_SOURCE[0]}")"
script_dir="$(dirname -- "$script_path")"
steam_script="${SUNSHINE_STEAM_CLOSE_SCRIPT:-$script_dir/steam-close-all.sh}"
heroic_script="${SUNSHINE_HEROIC_CLOSE_SCRIPT:-$script_dir/heroic-close-all.sh}"

state_home="${XDG_STATE_HOME:-$HOME/.local/state}"
log_dir="$state_home/bazzite-sunshine-manager"
log_file="$log_dir/session.log"
lock_file="$log_dir/cleanup.lock"
mkdir -p "$log_dir"

exec >>"$log_file" 2>&1
if command -v flock >/dev/null 2>&1; then
  exec 9>"$lock_file"
  flock 9
fi

printf '%s stop uid=%s user=%s\n' \
  "$(date '+%Y-%m-%d %H:%M:%S%z')" "$(id -u)" "$(id -un)"

steam_args=(--timeout "$timeout")
heroic_args=(--timeout "$timeout")
(( keep_steam_client )) && steam_args+=(--keep-client)
(( include_heroic_runners )) && heroic_args+=(--include-runners)
if (( force )); then
  steam_args+=(--kill)
  heroic_args+=(--kill)
fi

status=0
if (( steam )); then
  if [[ ! -x "$steam_script" ]]; then
    printf '[steam] helper is missing or not executable: %s\n' "$steam_script"
    status=1
  elif "$steam_script" "${steam_args[@]}"; then
    printf '%s\n' '[steam] rc=0'
  else
    rc=$?
    printf '[steam] rc=%s\n' "$rc"
    status=1
  fi
fi

if (( heroic )); then
  if [[ ! -x "$heroic_script" ]]; then
    printf '[heroic] helper is missing or not executable: %s\n' "$heroic_script"
    status=1
  elif "$heroic_script" "${heroic_args[@]}"; then
    printf '%s\n' '[heroic] rc=0'
  else
    rc=$?
    printf '[heroic] rc=%s\n' "$rc"
    status=1
  fi
fi

printf '%s stop-complete status=%s\n' "$(date '+%Y-%m-%d %H:%M:%S%z')" "$status"
exit "$status"
