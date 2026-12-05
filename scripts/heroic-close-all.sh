#!/usr/bin/env bash
# Close Heroic for the current user and optionally include its child runners.

set -euo pipefail

timeout="${TIMEOUT:-3}"
do_kill=0
dry_run=0
include_runners=0

usage() {
  cat <<EOF
Usage: ${0##*/} [--dry-run] [--kill] [--timeout SEC] [--include-runners]
  --dry-run          Show what would be terminated without sending signals
  --kill             SIGKILL survivors after the TERM timeout
  --timeout SEC      TERM grace period (default: $timeout)
  --include-runners  Include all current descendants of Heroic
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
    --include-runners) include_runners=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ ! "$timeout" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
  printf 'Invalid timeout: %s\n' "$timeout" >&2
  exit 2
fi

uid="$(id -u)"

log() { printf '%s\n' "$*" >&2; }
process_name() { ps -o comm= -p "$1" 2>/dev/null || true; }
do_signal() {
  local signal="$1" pid="$2"
  if (( dry_run )); then
    printf '[dry-run] kill -%s %s  # %s\n' "$signal" "$pid" "$(process_name "$pid")"
  else
    kill "-$signal" "$pid" 2>/dev/null || true
  fi
}

is_heroic_cmdline() {
  local pid="$1" command_line
  [[ -r "/proc/$pid/cmdline" ]] || return 1
  command_line="$(tr '\0' ' ' 2>/dev/null <"/proc/$pid/cmdline" || true)"
  [[ "$command_line" =~ (^|[[:space:]])heroic([[:space:]]|$) ]] && return 0
  [[ "$command_line" =~ com\.heroicgameslauncher\.hgl ]] && return 0
  [[ "$command_line" =~ /app/bin/heroic ]] && return 0
  [[ "$command_line" =~ zypak-helper.*com\.heroicgameslauncher\.hgl ]] && return 0
  return 1
}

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
    for child in ${children["$current"]-}; do queue+=("$child"); done
  done
  ((${#output[@]})) && printf '%s\n' "${output[@]}"
}

heroic_roots=()
for process_dir in /proc/[0-9]*; do
  pid="${process_dir##*/}"
  [[ "$pid" != "$$" ]] || continue
  owner="$(stat -c '%u' "$process_dir" 2>/dev/null || true)"
  [[ "$owner" == "$uid" ]] || continue
  is_heroic_cmdline "$pid" && heroic_roots+=("$pid")
done

if ((${#heroic_roots[@]} == 0)); then
  log 'No Heroic processes found for this user.'
  exit 0
fi

declare -A targets=()
for pid in "${heroic_roots[@]}"; do targets["$pid"]=1; done
if (( include_runners )); then
  for root in "${heroic_roots[@]}"; do
    while IFS= read -r pid; do
      [[ -n "$pid" && "$pid" != "$$" ]] && targets["$pid"]=1
    done < <(descendants_of "$root")
  done
fi

final=()
for pid in "${!targets[@]}"; do
  [[ -d "/proc/$pid" ]] || continue
  owner="$(stat -c '%u' "/proc/$pid" 2>/dev/null || true)"
  [[ "$owner" == "$uid" ]] && final+=("$pid")
done

if ((${#final[@]} == 0)); then
  log 'Nothing to close.'
  exit 0
fi

log "Closing Heroic processes: ${#final[@]} PIDs"
for pid in "${final[@]}"; do do_signal TERM "$pid"; done
(( dry_run )) || sleep "$timeout"

if (( do_kill )); then
  survivors=()
  for pid in "${final[@]}"; do
    kill -0 "$pid" 2>/dev/null && survivors+=("$pid")
  done
  if ((${#survivors[@]})); then
    log "KILL ${#survivors[@]} stubborn PIDs..."
    for pid in "${survivors[@]}"; do do_signal KILL "$pid"; done
  fi
fi
