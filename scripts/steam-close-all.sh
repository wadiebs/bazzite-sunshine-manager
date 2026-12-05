#!/usr/bin/env bash
# Close Steam games for the current user, optionally including the client.

set -euo pipefail

timeout="${TIMEOUT:-3}"
do_kill=0
dry_run=0
keep_client=0

usage() {
  cat <<EOF
Usage: ${0##*/} [--dry-run] [--kill] [--timeout SEC] [--keep-client]
  --dry-run       Show what would be terminated without sending signals
  --kill          SIGKILL survivors after the TERM timeout
  --timeout SEC   TERM grace period (default: $timeout)
  --keep-client   Target games only and leave the Steam client intact
EOF
}

while (($#)); do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    --kill) do_kill=1; shift ;;
    --timeout)
      (($# >= 2)) || { printf '%s\n' '--timeout requires a value.' >&2; exit 2; }
      timeout="$2"; shift 2
      ;;
    --keep-client) keep_client=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ ! "$timeout" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
  printf 'Invalid timeout: %s\n' "$timeout" >&2
  exit 2
fi

uid="$(id -u)"
me="$(id -un)"

log() { printf '%s\n' "$*" >&2; }
do_signal() {
  local signal="$1" pid="$2"
  if (( dry_run )); then
    printf '[dry-run] kill -%s %s  # %s\n' \
      "$signal" "$pid" "$(ps -o comm= -p "$pid" 2>/dev/null || true)"
  else
    kill "-$signal" "$pid" 2>/dev/null || true
  fi
}

mapfile -t steam_pids < <(pgrep -u "$uid" -x steam 2>/dev/null || true)
if ((${#steam_pids[@]} == 0)); then
  mapfile -t steam_pids < <(pgrep -u "$uid" -f '/steam.sh|/usr/bin/steam' 2>/dev/null || true)
fi

declare -A children=()
for process_dir in /proc/[0-9]*; do
  pid="${process_dir##*/}"
  owner="$(stat -c '%u' "$process_dir" 2>/dev/null || true)"
  [[ "$owner" == "$uid" && -r "$process_dir/status" ]] || continue
  ppid="$(sed -n 's/^PPid:[[:space:]]*\([0-9]\+\).*$/\1/p' "$process_dir/status" 2>/dev/null)"
  [[ -n "$ppid" ]] && children["$ppid"]+="$pid "
done

descendants_of() {
  local -A seen=()
  local queue=("$@") output=() current child
  while ((${#queue[@]})); do
    current="${queue[0]}"
    queue=("${queue[@]:1}")
    [[ -n "$current" && -z "${seen[$current]:-}" ]] || continue
    seen["$current"]=1
    output+=("$current")
    for child in ${children["$current"]-}; do
      queue+=("$child")
    done
  done
  ((${#output[@]})) && printf '%s\n' "${output[@]}"
}

# Nonzero Steam IDs distinguish games from the client (which commonly uses 0).
steam_game_pids=()
for process_dir in /proc/[0-9]*; do
  pid="${process_dir##*/}"
  owner="$(stat -c '%u' "$process_dir" 2>/dev/null || true)"
  [[ "$owner" == "$uid" && -r "$process_dir/environ" ]] || continue
  environment="$(tr '\0' '\n' 2>/dev/null <"$process_dir/environ" || true)"
  if grep -Eq '^(SteamAppId|SteamGameId)=[1-9][0-9]*$' <<<"$environment"; then
    steam_game_pids+=("$pid")
  fi
done

declare -A targets=()
add_process_tree() {
  local root process
  for root in "$@"; do
    while IFS= read -r process; do
      [[ -n "$process" ]] && targets["$process"]=1
    done < <(descendants_of "$root")
  done
}

if (( keep_client )); then
  add_process_tree "${steam_game_pids[@]}"
else
  add_process_tree "${steam_pids[@]}"
  add_process_tree "${steam_game_pids[@]}"
fi

final_terms=()
for pid in "${!targets[@]}"; do
  [[ "$pid" != "$$" && -d "/proc/$pid" ]] || continue
  owner="$(stat -c '%u' "/proc/$pid" 2>/dev/null || true)"
  [[ "$owner" == "$uid" ]] && final_terms+=("$pid")
done

if (( ! keep_client )); then
  if (( dry_run )); then
    log '[dry-run] request Steam client shutdown'
  elif command -v steam >/dev/null 2>&1; then
    steam -shutdown >/dev/null 2>&1 || true
    sleep 0.7
  elif command -v flatpak >/dev/null 2>&1; then
    flatpak run com.valvesoftware.Steam -shutdown >/dev/null 2>&1 || true
    sleep 0.7
  fi
fi

if ((${#final_terms[@]} == 0)); then
  log "No Steam-related processes found for user '$me'."
  exit 0
fi

log "TERM ${#final_terms[@]} Steam-related PIDs..."
for pid in "${final_terms[@]}"; do do_signal TERM "$pid"; done
(( dry_run )) || sleep "$timeout"

if (( do_kill )); then
  survivors=()
  for pid in "${final_terms[@]}"; do
    kill -0 "$pid" 2>/dev/null && survivors+=("$pid")
  done
  if ((${#survivors[@]})); then
    log "KILL ${#survivors[@]} stubborn PIDs..."
    for pid in "${survivors[@]}"; do do_signal KILL "$pid"; done
  fi
fi
