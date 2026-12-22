#!/bin/bash
# fpaster: Append Paste To File
# Invoked by the "Append Paste To File" Quick Action.
# Receives one file path as $1 (Automator passes the Finder selection as arguments).

set -euo pipefail

# Automator runs scripts with no locale, so pbpaste would emit Mac Roman and
# turn anything outside it into "?". Force UTF-8.
export LC_ALL=en_US.UTF-8

readonly TITLE="fpaster: Append Paste To File"
readonly ALLOWED_EXTS="md markdown txt text"

_alert() {
	osascript -e "display alert \"fpaster\" message \"$1\" as critical" >/dev/null 2>&1 || true
}

_notify() {
	osascript -e "display notification \"$1\" with title \"fpaster\"" >/dev/null 2>&1 || true
}

TARGET_FILE="${1:-}"
if [[ -z "$TARGET_FILE" || ! -f "$TARGET_FILE" ]]; then
	_alert "No file selected. Right-click a text or markdown file."
	exit 1
fi

# Extension allowlist.
ext_raw="${TARGET_FILE##*.}"
ext="$(printf '%s' "$ext_raw" | tr '[:upper:]' '[:lower:]')"
allowed=0
for e in $ALLOWED_EXTS; do
	[[ "$ext" == "$e" ]] && allowed=1 && break
done
if [[ $allowed -eq 0 ]]; then
	_alert "Only .md, .markdown, .txt, .text files are supported. Got: .$ext_raw"
	exit 1
fi

CLIP="$(pbpaste)"
if [[ -z "$CLIP" ]]; then
	_alert "Clipboard is empty."
	exit 1
fi

TIMESTAMP="$(date '+%Y-%m-%d %H:%M')"

append_with_separator() {
	local file="$1"
	local content="$2"
	local ts="$3"

	# If the file has content, make sure it ends in a newline, then add a
	# blank line so "---" doesn't butt against the last line.
	if [[ -s "$file" ]]; then
		# Command substitution strips trailing newlines, so append a sentinel.
		local last_byte
		last_byte="$(tail -c 1 "$file"; printf x)"
		last_byte="${last_byte%x}"
		if [[ "$last_byte" != $'\n' ]]; then
			printf '\n' >> "$file"
		fi
		printf '\n' >> "$file"
	fi

	# Strip any trailing newlines from $content so the final file ends in
	# exactly one \n (added by the printf below).
	while [[ "${content: -1}" == $'\n' ]]; do
		content="${content%$'\n'}"
	done

	printf -- '---\n*%s*\n\n%s\n' "$ts" "$content" >> "$file"
}

append_with_separator "$TARGET_FILE" "$CLIP" "$TIMESTAMP"

_notify "Appended to $(basename "$TARGET_FILE")"
