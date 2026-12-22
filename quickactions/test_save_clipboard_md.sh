#!/bin/zsh
# Runs the Quick Action the way Automator does (empty environment), using the
# Find pasteboard so the real clipboard is left alone.
set -eu

script="${1:-${0:A:h}/save_clipboard_md.sh}"
dir="$(mktemp -d)"
old="$(LANG=en_US.UTF-8 /usr/bin/pbpaste -pboard find)"
trap 'print -rn -- "$old" | LANG=en_US.UTF-8 /usr/bin/pbcopy -pboard find' EXIT

run() {
    env -i HOME="$HOME" CLIPSAVE_PBOARD=find CLIPSAVE_TARGET="$1" /bin/zsh "$script" >/dev/null
}
copy() { print -r -- "$1" | LANG=en_US.UTF-8 /usr/bin/pbcopy -pboard find }
fail() { print -u2 "FAIL: $1"; exit 1 }
LC_ALL=en_US.UTF-8

body='# Café “quotes” — π ✅ 中文'
copy "$body"
run "FOLDER:$dir"
files=("$dir"/*.md(N))
(( $#files == 1 )) || fail "expected one file, got $#files"
[[ "$(<$files[1])" == "$body" ]] || fail "content differs: $(xxd $files[1] | head -3)"
[[ "$(stat -f %Lp $files[1])" == 644 ]] || fail "new file mode $(stat -f %Lp $files[1])"

print -r -- 'start' > "$dir/notes.md"; chmod 664 "$dir/notes.md"
run "FILE:$dir/notes.md"
[[ "$(<$dir/notes.md)" == $'start\n\n'"$body" ]] || fail "append content"
[[ "$(stat -f %Lp $dir/notes.md)" == 664 ]] || fail "append changed mode to $(stat -f %Lp $dir/notes.md)"

pad=""
long="# ${(l:200::中:)pad}"
copy "$long"
run "FOLDER:$dir" || fail "long multibyte title"

mkdir "$dir/clicked"
env -i HOME="$HOME" CLIPSAVE_PBOARD=find /bin/zsh "$script" "$dir/clicked" >/dev/null
clicked=("$dir"/clicked/*.md(N))
(( $#clicked == 1 )) || fail "a clicked folder was ignored"

print "ok"
