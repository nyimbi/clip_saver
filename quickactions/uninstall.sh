#!/bin/bash
# Takes the three Quick Actions out of Services and keeps them in the backup folder.
set -euo pipefail

SERVICES_DIR="${SERVICES_DIR:-$HOME/Library/Services}"
BACKUP_DIR="${BACKUP_DIR:-$HOME/Library/Application Support/Clipboard_saver/workflow-backups}"
STAMP="$(date +%Y%m%d-%H%M%S)"

mkdir -p "$BACKUP_DIR"
for name in "Save Clipboard as Markdown" "Paste Into New File" "Append Paste To File"; do
	if [[ -d "$SERVICES_DIR/$name.workflow" ]]; then
		mv "$SERVICES_DIR/$name.workflow" "$BACKUP_DIR/$name.$STAMP.workflow"
		echo "removed: $name"
	fi
done
/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true
