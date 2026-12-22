#!/bin/zsh
# All three Quick Action scripts, run with the empty environment Automator gives
# them, plus an install into a throwaway Services folder.
set -eu
here="${0:A:h}"
"$here/test_save_clipboard_md.sh"

tmp="$(mktemp -d)"
old="$(LANG=en_US.UTF-8 /usr/bin/pbpaste -pboard find)"
trap 'print -rn -- "$old" | LANG=en_US.UTF-8 /usr/bin/pbcopy -pboard find' EXIT
fail() { print -u2 "FAIL: $1"; exit 1 }

# Stubs: the clipboard is the Find pasteboard, and the name dialog says "new.md".
print -r -- '#!/bin/sh
exec /usr/bin/pbpaste -pboard find' > "$tmp/pbpaste"
print -r -- '#!/bin/sh
[ $# -eq 0 ] && echo "${TYPED:-new.md}"; exit 0' > "$tmp/osascript"
chmod +x "$tmp/pbpaste" "$tmp/osascript"
run() { env -i PATH="$tmp:/usr/bin:/bin" /bin/bash "$here/$1" "$2" >/dev/null }

body='Café “quotes” — π ✅ 中文'
print -rn -- "$body" | LANG=en_US.UTF-8 /usr/bin/pbcopy -pboard find
LC_ALL=en_US.UTF-8
run paste-new-file.sh "$tmp"
[[ "$(<$tmp/new.md)" == "$body" ]] || fail "paste-new-file content"
print -r -- start > "$tmp/a.md"
run paste-append-file.sh "$tmp/a.md"
[[ "$(<$tmp/a.md)" == *"$body" ]] || fail "paste-append-file content"

mkdir "$tmp/in"
env -i PATH="$tmp:/usr/bin:/bin" TYPED='../.sneaky/name' /bin/bash "$here/paste-new-file.sh" "$tmp/in" >/dev/null
[[ -f "$tmp/in/-.sneaky-name.md" ]] || fail "typed path escaped or lost: $(ls -A $tmp/in $tmp)"

SERVICES_DIR="$tmp/Services" BACKUP_DIR="$tmp/backups" "$here/install.sh" >/dev/null
bundles=("$tmp"/Services/*.workflow(N))
(( $#bundles == 3 )) || fail "expected 3 workflows, got $#bundles"
grep -q 'save_clipboard_md.sh" "$@"' "$tmp/Services/Save Clipboard as Markdown.workflow/Contents/document.wflow" \
	|| fail "the clicked item is not passed to the script"
print "ok"
