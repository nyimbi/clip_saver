#!/bin/zsh

# ============================================================================
# Save Clipboard as Markdown
#
# Finder Quick Action:
#
#   Right-click a folder
#       -> creates a new Markdown file from the clipboard
#
#   Right-click an existing .md / .markdown file
#       -> appends the clipboard contents to that file
#
# Clipboard source:
#   pbpaste
#
# No HTML conversion is performed. The Markdown supplied by ChatGPT is
# preserved as Markdown.
# ============================================================================

set -euo pipefail

# Automator runs scripts with no locale, so pbpaste would emit Mac Roman and
# turn anything outside it into "?". Force UTF-8.
export LC_ALL=en_US.UTF-8

# Overridable so the test can run without Finder or the real clipboard.
readonly PBPASTE_BOARD="${CLIPSAVE_PBOARD:-general}"

# ----------------------------------------------------------------------------
# Configuration
# ----------------------------------------------------------------------------

readonly APP_NAME="Save Clipboard as Markdown"

# Add YAML front matter to newly-created files.
# 0 = disabled
# 1 = enabled
readonly ADD_FRONTMATTER=0

# Open a newly-created file after saving.
# 0 = disabled
# 1 = enabled
readonly OPEN_AFTER_SAVE=0

# Show a macOS notification after successful operation.
# 0 = disabled
# 1 = enabled
readonly SHOW_NOTIFICATION=1

# Maximum filename length for newly-created Markdown files.
readonly MAX_FILENAME_LENGTH=180

# ----------------------------------------------------------------------------
# Utility functions
# ----------------------------------------------------------------------------

notify() {
    local message="$1"

    if [[ "$SHOW_NOTIFICATION" -eq 1 ]]; then
        /usr/bin/osascript \
            -e 'on run argv' \
            -e 'display notification (item 1 of argv) with title "Save Clipboard as Markdown"' \
            -e 'end run' \
            "$message" >/dev/null 2>&1 || true
    fi
}

error_message() {
    local message="$1"

    /usr/bin/osascript \
        -e 'on run argv' \
        -e 'display alert "Save Clipboard as Markdown" message (item 1 of argv) as critical' \
        -e 'end run' \
        "$message" >/dev/null 2>&1 || true

    exit 1
}

# ----------------------------------------------------------------------------
# Determine what the user right-clicked
#
# Returns:
#
#   FOLDER:<path>
#       A folder was selected.
#
#   FILE:<path>
#       A Markdown file was selected.
#
#   OTHER
#       Something else was selected.
#
# If there is no useful selection, use the front Finder window's folder.
# ----------------------------------------------------------------------------

# The item that was right-clicked, when the Quick Action passed exactly one.
target_from_argument() {
    if [[ $# -ne 1 ]]; then
        return 0
    elif [[ -d "$1" ]]; then
        print -r -- "FOLDER:$1"
    elif [[ -f "$1" && "${1:l}" == *.(md|markdown) ]]; then
        print -r -- "FILE:$1"
    else
        print -r -- "OTHER"
    fi
}

FINDER_TARGET="${CLIPSAVE_TARGET:-$(target_from_argument "$@")}"
[[ -n "$FINDER_TARGET" ]] || FINDER_TARGET="$(
    /usr/bin/osascript <<'APPLESCRIPT'
tell application "Finder"

    if (count of Finder windows) = 0 then
        return "OTHER"
    end if

    set currentWindow to front Finder window
    set selectedItems to selection

    -- ------------------------------------------------------------
    -- Exactly one item selected
    -- ------------------------------------------------------------

    if (count of selectedItems) = 1 then

        set selectedItem to item 1 of selectedItems

        try
            if (class of selectedItem is folder) then
                return "FOLDER:" & (POSIX path of (selectedItem as alias))
            end if
        end try

        try
            if (class of selectedItem is document file) then

                set itemPath to POSIX path of (selectedItem as alias)
                set itemName to name of selectedItem

                -- Convert to lowercase for extension comparison.
                set lowerName to do shell script "/usr/bin/printf '%s' " & quoted form of itemName & " | /usr/bin/tr '[:upper:]' '[:lower:]'"

                if lowerName ends with ".md" or lowerName ends with ".markdown" then
                    return "FILE:" & itemPath
                end if

                return "OTHER"
            end if
        end try

    end if

    -- ------------------------------------------------------------
    -- Nothing useful selected.
    --
    -- Use the folder currently displayed by Finder.
    -- ------------------------------------------------------------

    try
        set currentFolder to (target of currentWindow) as alias
        return "FOLDER:" & (POSIX path of currentFolder)
    on error
        return "OTHER"
    end try

end tell
APPLESCRIPT
)"

# ----------------------------------------------------------------------------
# Validate Finder target
# ----------------------------------------------------------------------------

if [[ "$FINDER_TARGET" == "OTHER" || -z "$FINDER_TARGET" ]]; then
    error_message "Select a folder or a Markdown file in Finder."
fi

TARGET_TYPE="${FINDER_TARGET%%:*}"
TARGET_PATH="${FINDER_TARGET#*:}"

if [[ -z "$TARGET_PATH" ]]; then
    error_message "Could not determine the Finder target."
fi

# ============================================================================
# MODE 1: APPEND TO EXISTING MARKDOWN FILE
# ============================================================================

if [[ "$TARGET_TYPE" == "FILE" ]]; then

    if [[ ! -f "$TARGET_PATH" ]]; then
        error_message "The selected Markdown file no longer exists."
    fi

    # ------------------------------------------------------------------------
    # Read clipboard into a temporary file first.
    #
    # This preserves the clipboard exactly, including trailing newlines.
    # ------------------------------------------------------------------------

    CLIPBOARD_FILE="$(mktemp "${TMPDIR:-/tmp}/clipboard-markdown.XXXXXX")"

    cleanup() {
        rm -f "$CLIPBOARD_FILE"
    }

    trap cleanup EXIT

    /usr/bin/pbpaste -pboard "$PBPASTE_BOARD" > "$CLIPBOARD_FILE"

    if [[ ! -s "$CLIPBOARD_FILE" ]]; then
        error_message "The clipboard is empty."
    fi

    # ------------------------------------------------------------------------
    # Create a temporary file in the SAME directory as the target.
    #
    # This allows mv(1) to be atomic on the same filesystem.
    # ------------------------------------------------------------------------

    TARGET_PATH="${TARGET_PATH:A}"
    TARGET_DIR="${TARGET_PATH:h}"
    TARGET_NAME="${TARGET_PATH:t}"

    TEMP_FILE="$(mktemp "$TARGET_DIR/.${TARGET_NAME}.append.XXXXXX")"

    # ------------------------------------------------------------------------
    # Preserve the existing file exactly, then append the clipboard.
    #
    # We ensure there is a newline boundary between the existing document
    # and the new ChatGPT turn.
    # ------------------------------------------------------------------------

    /bin/cp -p "$TARGET_PATH" "$TEMP_FILE"

    # Determine whether the existing file ends with a newline.
    if [[ -s "$TARGET_PATH" ]]; then
        LAST_BYTE="$(
            /usr/bin/tail -c 1 "$TARGET_PATH" |
            /usr/bin/od -An -t x1 |
            /usr/bin/tr -d '[:space:]'
        )"

        if [[ "$LAST_BYTE" != "0a" ]]; then
            /usr/bin/printf '\n' >> "$TEMP_FILE"
        fi
    fi

    # Add one blank line between ChatGPT turns.
    /usr/bin/printf '\n' >> "$TEMP_FILE"

    # Append the clipboard exactly as supplied by pbpaste.
    /bin/cat "$CLIPBOARD_FILE" >> "$TEMP_FILE"

    # Ensure the resulting Markdown document terminates with a newline.
    if [[ -s "$TEMP_FILE" ]]; then
        LAST_BYTE="$(
            /usr/bin/tail -c 1 "$TEMP_FILE" |
            /usr/bin/od -An -t x1 |
            /usr/bin/tr -d '[:space:]'
        )"

        if [[ "$LAST_BYTE" != "0a" ]]; then
            /usr/bin/printf '\n' >> "$TEMP_FILE"
        fi
    fi

    # ------------------------------------------------------------------------
    # Atomic replacement.
    # ------------------------------------------------------------------------

    /bin/mv "$TEMP_FILE" "$TARGET_PATH"

    notify "Appended clipboard to ${TARGET_NAME}"

    exit 0
fi

# ============================================================================
# MODE 2: CREATE NEW MARKDOWN FILE IN FOLDER
# ============================================================================

if [[ "$TARGET_TYPE" != "FOLDER" ]]; then
    error_message "Select a folder or a Markdown file."
fi

DESTINATION="$TARGET_PATH"

if [[ ! -d "$DESTINATION" ]]; then
    error_message "The selected destination folder does not exist."
fi

# ----------------------------------------------------------------------------
# Read clipboard directly with pbpaste.
#
# We write to a temporary file rather than using a shell variable so that
# large Markdown documents and trailing newlines are preserved.
# ----------------------------------------------------------------------------

CLIPBOARD_FILE="$(mktemp "${TMPDIR:-/tmp}/clipboard-markdown.XXXXXX")"

cleanup() {
    rm -f "$CLIPBOARD_FILE"
}

trap cleanup EXIT

/usr/bin/pbpaste -pboard "$PBPASTE_BOARD" > "$CLIPBOARD_FILE"

if [[ ! -s "$CLIPBOARD_FILE" ]]; then
    error_message "The clipboard is empty."
fi

# ----------------------------------------------------------------------------
# Extract the first Markdown heading as the filename.
#
# Examples:
#
#   # My Conversation
#   ## Project Architecture
#   ### EASF Training Notes
# ----------------------------------------------------------------------------

TITLE="$(
    /usr/bin/grep -m 1 -E '^#{1,6}[[:space:]]+' "$CLIPBOARD_FILE" 2>/dev/null |
    /usr/bin/sed -E 's/^#{1,6}[[:space:]]+//' |
    /usr/bin/sed -E 's/[[:space:]]+#+[[:space:]]*$//' |
    /usr/bin/sed -E 's/[[:space:]]+$//' ||
    true
)"

# ----------------------------------------------------------------------------
# Fallback: first non-empty line.
# ----------------------------------------------------------------------------

if [[ -z "$TITLE" ]]; then
    TITLE="$(
        /usr/bin/awk '
            NF {
                print
                exit
            }
        ' "$CLIPBOARD_FILE"
    )"
fi

if [[ -z "$TITLE" ]]; then
    TITLE="Clipboard"
fi

# ----------------------------------------------------------------------------
# Clean Markdown formatting from filename.
# ----------------------------------------------------------------------------

TITLE="$(
    /usr/bin/printf '%s' "$TITLE" |
    /usr/bin/sed -E \
        -e 's/^[#]+[[:space:]]*//' \
        -e 's/\*\*//g' \
        -e 's/__//g' \
        -e 's/\*//g' \
        -e 's/_//g' \
        -e 's/`//g' \
        -e 's/[[:space:]]+/ /g' \
        -e 's/^[[:space:]]+//' \
        -e 's/[[:space:]]+$//'
)"

# ----------------------------------------------------------------------------
# Remove characters that macOS filenames should not contain.
# ----------------------------------------------------------------------------

TITLE="$(
    /usr/bin/printf '%s' "$TITLE" |
    /usr/bin/sed -E 's#[/:*?"<>|]#-#g'
)"

# ----------------------------------------------------------------------------
# Limit filename length.
# ----------------------------------------------------------------------------

TITLE="$(/usr/bin/printf '%s' "$TITLE" | /usr/bin/tr -d '[:cntrl:]')"
TITLE="${TITLE:0:$MAX_FILENAME_LENGTH}"

# A leading dot would hide the file.
while [[ "$TITLE" == .* ]]; do
    TITLE="${TITLE#.}"
done

# The limit is 255 bytes, not characters; leave room for " (n).md".
while (( $(/usr/bin/printf '%s' "$TITLE" | /usr/bin/wc -c) > 240 )); do
    TITLE="${TITLE[1,-2]}"
done

if [[ -z "$TITLE" ]]; then
    TITLE="Clipboard"
fi

# ----------------------------------------------------------------------------
# Determine an unused filename.
#
#   Conversation.md
#   Conversation (1).md
#   Conversation (2).md
#   ...
# ----------------------------------------------------------------------------

BASE_NAME="$TITLE"
OUTPUT_FILE="$DESTINATION/${BASE_NAME}.md"
COUNTER=1

while [[ -e "$OUTPUT_FILE" ]]; do
    OUTPUT_FILE="$DESTINATION/${BASE_NAME} (${COUNTER}).md"
    ((COUNTER++))
done

# ----------------------------------------------------------------------------
# Create output atomically.
# ----------------------------------------------------------------------------

TEMP_OUTPUT="$(mktemp "$DESTINATION/.clipboard-markdown.XXXXXX")"

# ----------------------------------------------------------------------------
# Optional YAML front matter.
# ----------------------------------------------------------------------------

if [[ "$ADD_FRONTMATTER" -eq 1 ]]; then
    CREATED_AT="$(/bin/date '+%Y-%m-%dT%H:%M:%S%z')"

    /usr/bin/printf '%s\n' \
        '---' \
        "title: \"$TITLE\"" \
        "created: \"$CREATED_AT\"" \
        'source: ChatGPT' \
        '---' \
        '' \
        >> "$TEMP_OUTPUT"
fi

# ----------------------------------------------------------------------------
# Preserve clipboard content exactly.
# ----------------------------------------------------------------------------

/bin/cat "$CLIPBOARD_FILE" >> "$TEMP_OUTPUT"

# Ensure final newline.
if [[ -s "$TEMP_OUTPUT" ]]; then
    LAST_BYTE="$(
        /usr/bin/tail -c 1 "$TEMP_OUTPUT" |
        /usr/bin/od -An -t x1 |
        /usr/bin/tr -d '[:space:]'
    )"

    if [[ "$LAST_BYTE" != "0a" ]]; then
        /usr/bin/printf '\n' >> "$TEMP_OUTPUT"
    fi
fi

# ----------------------------------------------------------------------------
# Atomic rename into final filename.
# ----------------------------------------------------------------------------

/bin/chmod '=rw' "$TEMP_OUTPUT"
/bin/mv "$TEMP_OUTPUT" "$OUTPUT_FILE"

# ----------------------------------------------------------------------------
# Optional opening of the new document.
# ----------------------------------------------------------------------------

if [[ "$OPEN_AFTER_SAVE" -eq 1 ]]; then
    /usr/bin/open "$OUTPUT_FILE"
fi

# ----------------------------------------------------------------------------
# Notification.
# ----------------------------------------------------------------------------

notify "Created ${OUTPUT_FILE:t}"

exit 0
