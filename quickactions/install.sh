#!/bin/bash
# Creates the three Finder Quick Actions. Each one runs a script in this folder,
# so re-run this if the repository moves.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICES_DIR="${SERVICES_DIR:-$HOME/Library/Services}"
BACKUP_DIR="${BACKUP_DIR:-$HOME/Library/Application Support/Clipboard_saver/workflow-backups}"
STAMP="$(date +%Y%m%d-%H%M%S)"

xml() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

# $1 menu name, $2 script, $3 accepted file UTI, $4 Automator input type
build() {
	local name="$1" script="$HERE/$2" uti="$3" input="$4"
	local bundle="$SERVICES_DIR/$name.workflow" command
	chmod +x "$script"
	if [[ -d "$bundle" ]]; then
		mkdir -p "$BACKUP_DIR"
		mv "$bundle" "$BACKUP_DIR/$name.$STAMP.workflow"
	fi
	mkdir -p "$bundle/Contents"

	command="for f in \"\$@\"; do \"$script\" \"\$f\"; done"
	# This one reads the Finder selection itself, so it must run exactly once.
	[[ "$2" == save_clipboard_md.sh ]] && command="\"$script\""

	cat >"$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>NSServices</key><array><dict>
	<key>NSMenuItem</key><dict><key>default</key><string>$name</string></dict>
	<key>NSMessage</key><string>runWorkflowAsService</string>
	<key>NSRequiredContext</key><dict><key>NSApplicationIdentifier</key><string>com.apple.finder</string></dict>
	<key>NSSendFileTypes</key><array><string>$uti</string></array>
</dict></array></dict></plist>
PLIST

	cat >"$bundle/Contents/document.wflow" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>AMApplicationVersion</key><string>2.10</string>
	<key>AMDocumentVersion</key><string>2</string>
	<key>actions</key><array><dict>
		<key>action</key><dict>
			<key>AMAccepts</key><dict>
				<key>Container</key><string>List</string>
				<key>Optional</key><true/>
				<key>Types</key><array><string>com.apple.cocoa.string</string></array>
			</dict>
			<key>AMActionVersion</key><string>2.0.3</string>
			<key>AMProvides</key><dict>
				<key>Container</key><string>List</string>
				<key>Types</key><array><string>com.apple.cocoa.string</string></array>
			</dict>
			<key>ActionBundlePath</key><string>/System/Library/Automator/Run Shell Script.action</string>
			<key>ActionName</key><string>Run Shell Script</string>
			<key>ActionParameters</key><dict>
				<key>COMMAND_STRING</key><string>$(xml "$command")</string>
				<key>CheckedForUserDefaultShell</key><true/>
				<key>inputMethod</key><integer>1</integer>
				<key>shell</key><string>/bin/bash</string>
				<key>source</key><string></string>
			</dict>
			<key>BundleIdentifier</key><string>com.apple.RunShellScript</string>
			<key>CFBundleVersion</key><string>2.0.3</string>
			<key>Class Name</key><string>RunShellScriptAction</string>
			<key>InputUUID</key><string>D1F1B1F0-0001-0000-0000-000000000001</string>
			<key>OutputUUID</key><string>D1F1B1F0-0002-0000-0000-000000000002</string>
			<key>UUID</key><string>D1F1B1F0-0003-0000-0000-000000000003</string>
			<key>arguments</key><dict/>
		</dict>
	</dict></array>
	<key>connectors</key><dict/>
	<key>workflowMetaData</key><dict>
		<key>serviceApplicationBundleID</key><string>com.apple.finder</string>
		<key>serviceInputTypeIdentifier</key><string>$input</string>
		<key>serviceOutputTypeIdentifier</key><string>com.apple.Automator.nothing</string>
		<key>serviceProcessesInput</key><integer>0</integer>
		<key>workflowTypeIdentifier</key><string>com.apple.Automator.servicesMenu</string>
	</dict>
</dict></plist>
PLIST
	plutil -lint -s "$bundle/Contents/Info.plist" "$bundle/Contents/document.wflow"
	echo "installed: $name"
}

mkdir -p "$SERVICES_DIR"
build "Save Clipboard as Markdown" save_clipboard_md.sh public.item com.apple.Automator.fileSystemObject
build "Paste Into New File" paste-new-file.sh public.folder com.apple.Automator.fileSystemObject.folder
build "Append Paste To File" paste-append-file.sh public.text com.apple.Automator.fileSystemObject.file
/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true
