on run argv
	set d to (POSIX file (item 1 of argv)) as alias
	with timeout of 30 seconds
		tell application "Finder"
			open d
			set w to container window of d
			set current view of w to icon view
			set toolbar visible of w to false
			set statusbar visible of w to false
			set bounds of w to {200, 140, 820, 640}
			set o to icon view options of w
			set arrangement of o to not arranged
			set icon size of o to 96
			set text size of o to 13
			set background picture of o to (POSIX file ((item 1 of argv) & "/.background/background.png")) as alias
			set position of item "DweckPaste.app" of d to {170, 150}
			set position of item "Applications" of d to {450, 150}
			set position of item "If macOS blocks DweckPaste.txt" of d to {310, 560}
			update d without registering applications
			delay 1
			close w
		end tell
	end timeout
end run
