#!/usr/bin/env bash
set -Eeuo pipefail

DEST="$HOME/.config/sunshine/helper"
TMP="$(mktemp -d)"

say() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
cleanup() {
  say "Cleaning up temporary files..."
  rm -rf "$TMP"
}
trap cleanup EXIT

# --- Pre-flight checks ---
for bin in curl unzip rsync; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Error: '$bin' is required but not installed."; exit 1; }
done

say "Destination: $DEST"
say "Working directory: $TMP"

# --- Download ---
say "Downloading repository archive..."
curl -fsSL -o "$TMP/repo.zip" "https://github.com/wadiebs/bazzite-sunshine-manager/archive/refs/heads/main.zip"
say "Download complete."

# --- Unzip ---
say "Unpacking archive..."
unzip -q "$TMP/repo.zip" -d "$TMP"
say "Unpack complete."

# --- Prepare destination ---
say "Creating destination directory (if needed)..."
mkdir -p "$DEST"

# --- Sync files ---
SRC_DIR="$(echo "$TMP"/bazzite-sunshine-manager-*)"
if [ ! -d "$SRC_DIR" ]; then
  echo "Error: Source directory not found at '$SRC_DIR'."
  exit 1
fi

say "Syncing files to $DEST ..."
rsync -a --delete --exclude=".git" --exclude=".github" "$SRC_DIR/" "$DEST/"
say "Sync complete."

# --- Ownership ---
CURRENT_USER="$(id -un)"
CURRENT_GROUP="$(id -gn)"
say "Setting ownership to $CURRENT_USER:$CURRENT_GROUP ..."
if chown -R "$CURRENT_USER:$CURRENT_GROUP" "$DEST" 2>/dev/null; then
  say "Ownership set successfully."
else
  say "Warning: Failed to change ownership. You may need to run this with sudo."
fi

# --- Permissions ---
say "Setting executable permissions"
chmod +x \
  "$DEST/sunshine-import.sh" \
  "$DEST/scripts/sunshine-session-do.sh" \
  "$DEST/scripts/sunshine-session-undo.sh" \
  "$DEST/scripts/steam-close-all.sh" \
  "$DEST/scripts/heroic-close-all.sh"

# --- Create/refresh the symlink in $HOME/.local/bin (create this folder if it doesn't exist) ---
LOCAL_BIN="$HOME/.local/bin"
mkdir -p "$LOCAL_BIN"
say "Creating command symlinks in $LOCAL_BIN"
ln -sfn "$DEST/sunshine-import.sh" "$LOCAL_BIN/sunshine-import"
ln -sfn "$DEST/scripts/sunshine-session-do.sh" "$LOCAL_BIN/sunshine-session-do"
ln -sfn "$DEST/scripts/sunshine-session-undo.sh" "$LOCAL_BIN/sunshine-session-undo"

# Persist ~/.local/bin for services launched by the systemd user manager.
ENVIRONMENT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/environment.d"
ENVIRONMENT_FILE="$ENVIRONMENT_DIR/90-bazzite-sunshine-manager.conf"
mkdir -p "$ENVIRONMENT_DIR"
printf '%s\n' 'PATH=${HOME}/.local/bin:$PATH' >"$ENVIRONMENT_FILE"
say "Configured user-service PATH in $ENVIRONMENT_FILE"

# Apply it immediately to services started after this installer finishes.
case ":${PATH:-}:" in
  *":$LOCAL_BIN:"*) ;;
  *) export PATH="$LOCAL_BIN${PATH:+:$PATH}" ;;
esac
if command -v systemctl >/dev/null 2>&1; then
  if systemctl --user set-environment "PATH=$PATH" 2>/dev/null; then
    say "Updated the current systemd user-manager PATH"
  else
    say "Warning: could not update the current systemd user-manager PATH"
  fi
fi

say "All done! Files are now in: $DEST"
say "Restart Sunshine before using session cleanup commands (or import with --restart)."
