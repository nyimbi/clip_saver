#!/bin/bash
# fpaster: Paste Into New File
# Invoked by the "Paste Into New File" Quick Action.
# Receives one folder path as $1 (Automator passes the Finder selection as arguments).

set -euo pipefail

# Automator runs scripts with no locale, so pbpaste would emit Mac Roman and
# turn anything outside it into "?". Force UTF-8.
export LC_ALL=en_US.UTF-8

readonly TITLE="fpaster: Paste Into New File"

_alert() {
	osascript -e "display alert \"fpaster\" message \"$1\" as critical" >/dev/null 2>&1 || true
}

_notify() {
	osascript -e "display notification \"$1\" with title \"fpaster\"" >/dev/null 2>&1 || true
}

TARGET_DIR="${1:-}"
if [[ -z "$TARGET_DIR" || ! -d "$TARGET_DIR" ]]; then
	_alert "No folder selected. Right-click a folder in Finder."
	exit 1
fi

CLIP="$(pbpaste)"
if [[ -z "$CLIP" ]]; then
	_alert "Clipboard is empty."
	exit 1
fi

# First non-empty line of the clipboard: used as the slug source.
FIRST_LINE="$(printf '%s' "$CLIP" | awk 'NF { print; exit }')"

slugify_first_line() {
	local input="$1"
	local s="$input"
	s="$(printf '%s' "$s" | sed -E 's/^[[:space:]]*[#*>_=~`-]+[[:space:]]*//')"
	# Strip diacritics via NFD + drop combining marks. perl ships with macOS
	# and handles this more reliably than iconv //TRANSLIT.
	s="$(printf '%s' "$s" | perl -CSAD -MUnicode::Normalize -ne 'chomp; my $x = NFD($_); $x =~ s/\pM//g; print $x' 2>/dev/null || printf '%s' "$s")"
	s="$(printf '%s' "$s" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')"
	s="${s:0:60}"
	s="${s%-}"
	printf '%s' "$s"
}

DEFAULT_SLUG="$(slugify_first_line "$FIRST_LINE")"
if [[ -z "$DEFAULT_SLUG" ]]; then
	DEFAULT_SLUG="paste-$(date '+%Y-%m-%d-%H%M%S')"
fi
DEFAULT_NAME="${DEFAULT_SLUG}.md"

# Prompt for filename: pre-fill with the slug.
RESPONSE=$(osascript <<APPLESCRIPT 2>/dev/null || echo ""
try
	set userResponse to text returned of (display dialog "Save clipboard as:" default answer "$DEFAULT_NAME" with title "$TITLE")
	return userResponse
on error
	return ""
end try
APPLESCRIPT
)

[[ -z "$RESPONSE" ]] && exit 0

# A typed name is a name, not a path: it must stay inside the chosen folder.
RESPONSE="$(printf '%s' "$RESPONSE" | tr -d '[:cntrl:]' | tr '/:' '--' | sed -E 's/^[[:space:].]+//; s/[[:space:]]+$//')"
[[ -z "$RESPONSE" ]] && RESPONSE="$DEFAULT_NAME"
case "$(printf '%s' "$RESPONSE" | tr '[:upper:]' '[:lower:]')" in
	*.md | *.markdown | *.txt) ;;
	*) RESPONSE="$RESPONSE.md" ;;
esac

TARGET_PATH="$TARGET_DIR/$RESPONSE"

if [[ -e "$TARGET_PATH" ]]; then
	# The name goes in as an argument so that quotes in it are never script.
	OVERWRITE=$(osascript - "$RESPONSE" "$TITLE" <<'APPLESCRIPT' 2>/dev/null || echo ""
on run argv
	try
		display dialog (quote & item 1 of argv & quote & " already exists in this folder. Overwrite?") buttons {"Cancel", "Overwrite"} default button "Cancel" with title (item 2 of argv)
		return "yes"
	on error
		return ""
	end try
end run
APPLESCRIPT
)
	[[ "$OVERWRITE" != "yes" ]] && exit 0
fi

printf '%s' "$CLIP" > "$TARGET_PATH"
_notify "Saved $RESPONSE"
