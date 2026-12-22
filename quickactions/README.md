# Finder Quick Actions

Three right-click actions that put clipboard text into a file. They work without
the app.

| Action | Right-click | Result |
|---|---|---|
| Save Clipboard as Markdown | a folder or a Markdown file | new file, or append to the file |
| Paste Into New File | a folder | asks for a name, writes a new file |
| Append Paste To File | a `.md` or `.txt` file | appends under a rule and a timestamp |

Install with `./install.sh`, remove with `./uninstall.sh`, test with `./test.sh`.

The installed actions run the scripts in this folder, so run `./install.sh` again
if you move the repository. Existing actions with the same names are moved to
`~/Library/Application Support/Clipboard_saver/workflow-backups/`.

Automator runs scripts with no locale. Each script sets `LC_ALL` to UTF-8 so that
`pbpaste` does not write Mac Roman.
