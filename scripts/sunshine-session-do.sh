#!/usr/bin/env bash
# Sunshine prep command: record the start of a managed streaming session.

set -euo pipefail

steam=0
heroic=0

usage() {
  cat <<'EOF'
Usage: sunshine-session-do (--steam | --heroic | --all)

Records which launcher family a Sunshine session is about to use.
EOF
}

while (($#)); do
  case "$1" in
    --steam) steam=1; shift ;;
    --heroic) heroic=1; shift ;;
    --all) steam=1; heroic=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

if (( ! steam && ! heroic )); then
  printf 'Select --steam, --heroic, or --all.\n' >&2
  exit 2
fi

state_home="${XDG_STATE_HOME:-$HOME/.local/state}"
log_dir="$state_home/bazzite-sunshine-manager"
log_file="$log_dir/session.log"
mkdir -p "$log_dir"

sources=()
(( steam )) && sources+=(steam)
(( heroic )) && sources+=(heroic)

printf '%s start sources=%s uid=%s user=%s\n' \
  "$(date '+%Y-%m-%d %H:%M:%S%z')" "${sources[*]}" "$(id -u)" "$(id -un)" \
  >>"$log_file"
