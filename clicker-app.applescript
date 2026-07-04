-- ClaudeAllowClicker — standalone background applet.
--
-- Launched with `open`, it becomes its OWN responsible process for macOS
-- Accessibility, so it works on macOS 12 (unlike the claude-code bundle, which
-- requires macOS 13). Grant THIS app Accessibility once.
--
-- It watches for macOS notification banners from Claude and clicks "Allow",
-- then quits after a set number of minutes.
--
-- Match settings are read from plain text files in the same folder, so they can
-- be tuned WITHOUT recompiling (which would reset the Accessibility grant):
--   markers.txt       one identifier substring per line (default: "Claude")
--   allow-labels.txt  one button label per line (default: "Allow")
--   duration.txt      minutes to run, or the word "forever" (default: 15)

-- Set at runtime to the folder CONTAINING this app (see resolveFolderPath, which
-- uses `path to me`). This literal is only a last-resort fallback and is normally
-- never used, so it is intentionally left empty.
property folderPath : ""
-- macOS notification banners may be owned by different system processes
-- depending on the OS version. Scan all of these. Override via processes.txt.
property defaultProcesses : {"NotificationCenter", "UserNotificationCenter"}
property defaultMarkers : {"Claude"}
-- The approve button on Claude banners reads "Allow once" (and occasionally
-- "Allow always"). Match these specific phrases — NOT a bare "Allow", which
-- could also match the banner's body text "Allow Claude to ...".
property defaultAllowLabels : {"Allow once", "Allow always"}
property defaultMinutes : 15

on run
	-- Make the app portable: find the folder this .app lives in, so config files
	-- and logs are read/written next to it no matter where it's moved.
	set folderPath to resolveFolderPath()
	logLine("launched (pid identity = ClaudeAllowClicker.app) folder=" & folderPath)

	set axOK to false
	try
		tell application "System Events" to set axOK to (UI elements enabled)
		logLine("UI elements enabled = " & axOK)
	on error e
		logLine("accessibility check raised error: " & e)
	end try
	if not axOK then
		logLine("ERROR: Accessibility not granted to ClaudeAllowClicker.app — enable it in System Settings > Privacy & Security > Accessibility, then relaunch.")
		return
	end if

	set procNames to readConfigList("processes.txt", defaultProcesses)
	set markers to readConfigList("markers.txt", defaultMarkers)
	set allowLabels to readConfigList("allow-labels.txt", defaultAllowLabels)
	set pollInterval to readPollInterval()
	-- runDur is "forever" / "once" / "diagnose", or a number of SECONDS.
	set runDur to readDuration()

	-- "diagnose" mode: dump EVERY window of all candidate notification processes,
	-- regardless of match, so we can see the real structure. Then quit.
	if runDur is "diagnose" then
		logLine("diagnose mode")
		diagnoseAll()
		tell me to quit
		return
	end if

	-- "once" mode: a single scan-and-click pass for testing, then quit.
	if runDur is "once" then
		logLine("single pass (once mode)")
		try
			set n to doPass(procNames, markers, allowLabels)
			logLine("once: clicked Allow x" & n)
		on error e
			logLine("once pass error: " & e)
		end try
		tell me to quit
		return
	end if

	if runDur is "forever" then
		logLine("watching forever (until quit), poll " & pollInterval & "s")
		set foreverMode to true
	else
		logLine("watching for " & runDur & " second(s), poll " & pollInterval & "s")
		set foreverMode to false
		set endTime to (current date) + runDur
	end if

	repeat
		try
			set n to doPass(procNames, markers, allowLabels)
			if n > 0 then logLine("clicked Allow x" & n)
		on error e
			logLine("pass error: " & e)
		end try
		if (not foreverMode) and ((current date) ≥ endTime) then exit repeat
		delay pollInterval
	end repeat

	logLine("exiting")
	tell me to quit
end run

-- One scan-and-click pass across all candidate notification processes.
-- Returns number of Allow buttons clicked.
on doPass(procNames, markers, allowLabels)
	set clickedCount to 0
	repeat with pnRef in procNames
		set pn to (pnRef as text)
		tell application "System Events"
			if (exists process pn) then
				set theWindows to {}
				try
					set theWindows to (every window of process pn)
				end try
				repeat with w in theWindows
					try
						-- Fetch the whole element tree ONCE (the expensive call),
						-- then run every check against this in-memory copy.
						set els to {}
						try
							set els to (entire contents of w)
						end try
						if my elsAreClaude(els, markers) then
							if my clickAllowInEls(els, allowLabels) then
								set clickedCount to clickedCount + 1
							else
								-- Saw a Claude banner but couldn't action it. Dump for calibration.
								my dumpWindow(w)
							end if
						end if
					on error
						-- banner vanished mid-scan; ignore
					end try
				end repeat
			end if
		end tell
	end repeat
	return clickedCount
end doPass

-- Does the already-fetched element list belong to a Claude notification?
-- Short-circuits as soon as a marker is found in any element's value.
on elsAreClaude(els, markers)
	tell application "System Events"
		repeat with e in els
			set t to ""
			try
				set t to (value of e) as text
			end try
			if t is not "" then
				repeat with marker in markers
					if t contains (marker as text) then return true
				end repeat
			end if
		end repeat
	end tell
	return false
end elsAreClaude

-- Approves a notification from its already-fetched element list. Returns true if
-- something worked. No extra tree fetches — operates on the in-memory list.
--   1) perform a matching AX action (how modern macOS exposes notification
--      actions like "Allow once" — this is the path that works)
--   2) fallback: click a matching button / menu button element
on clickAllowInEls(els, allowLabels)
	tell application "System Events"
		-- Strategy 1: a matching AX action on any element.
		repeat with e in els
			set acts to {}
			try
				set acts to (actions of e)
			end try
			repeat with a in acts
				set hay to ""
				try
					set hay to hay & " " & ((name of a) as text)
				end try
				try
					set hay to hay & " " & ((description of a) as text)
				end try
				if not ((hay contains "Don't Allow") or (hay contains "Deny") or (hay contains "Block")) then
					repeat with lbl in allowLabels
						if hay contains (lbl as text) then
							try
								perform a
								return true
							end try
						end if
					end repeat
				end if
			end repeat
		end repeat
		-- Strategy 2 (fallback): a matching (menu) button element.
		repeat with e in els
			set rl to ""
			try
				set rl to (role of e) as text
			end try
			if (rl is "AXButton") or (rl is "AXMenuButton") then
				if my buttonMatches(e, allowLabels) then
					try
						click e
						return true
					end try
				end if
			end if
		end repeat
	end tell
	return false
end clickAllowInEls

on buttonMatches(b, allowLabels)
	tell application "System Events"
		set nm to ""
		set ttl to ""
		try
			set nm to (name of b) as text
		end try
		try
			set ttl to (title of b) as text
		end try
		set hay to nm & " | " & ttl
		-- Never click a negative/decline button.
		if (hay contains "Don't Allow") or (hay contains "Deny") or (hay contains "Block") then return false
		-- AppleScript `contains` is case-insensitive by default.
		repeat with lbl in allowLabels
			if hay contains (lbl as text) then return true
		end repeat
	end tell
	return false
end buttonMatches

-- Dumps every window of every candidate notification process to the calibration
-- file, regardless of content. Used to discover the real structure.
on diagnoseAll()
	set candidates to {"NotificationCenter", "UserNotificationCenter"}
	set report to "##### DIAGNOSE " & (do shell script "date '+%Y-%m-%d %H:%M:%S'") & " #####" & linefeed
	repeat with procName in candidates
		set pn to (procName as text)
		set wc to -1
		tell application "System Events"
			if (exists process pn) then
				try
					set wc to (count of windows of process pn)
				end try
			end if
		end tell
		logLine("diagnose: process '" & pn & "' window count = " & wc)
		set report to report & "process '" & pn & "': " & wc & " window(s)" & linefeed
		if wc > 0 then
			repeat with wi from 1 to wc
				tell application "System Events"
					set wsr to ""
					try
						set wsr to (subrole of (window wi of process pn)) as text
					end try
					set report to report & "  --- window " & wi & " subrole=" & wsr & " : every element ---" & linefeed
					set els to {}
					try
						set els to (entire contents of (window wi of process pn))
					end try
					set idx to 0
					repeat with e in els
						set idx to idx + 1
						set rl to ""
						set sr to ""
						set nm to ""
						set tl to ""
						set vl to ""
						set pos to ""
						set actNames to ""
						try
							set rl to (role of e) as text
						end try
						try
							set sr to (subrole of e) as text
						end try
						try
							set nm to (name of e) as text
						end try
						try
							set tl to (title of e) as text
						end try
						try
							set vl to (value of e) as text
						end try
						try
							set pos to ((position of e) as text) & " " & ((size of e) as text)
						end try
						try
							repeat with a in (actions of e)
								try
									set actNames to actNames & "{" & ((name of a) as text) & ":" & ((description of a) as text) & "}"
								end try
							end repeat
						end try
						set report to report & "    [" & idx & "] role=" & rl & " subrole=" & sr & " name=[" & nm & "] title=[" & tl & "] value=[" & vl & "] pos=" & pos & " actions=" & actNames & linefeed
					end repeat
				end tell
			end repeat
		end if
	end repeat
	try
		do shell script "cat >> " & quoted form of (folderPath & "/calibration-dump.txt") & " <<'DIAGEOF'
" & report & "
DIAGEOF"
		logLine("diagnose written to calibration-dump.txt")
	on error e
		logLine("diagnose write failed: " & e)
	end try
end diagnoseAll

-- Writes the UI tree of one window to the calibration file (for label tuning).
on dumpWindow(w)
	tell application "System Events"
		set out to "=== Claude banner seen, no Allow match (" & (do shell script "date '+%H:%M:%S'") & ") ===" & linefeed
		try
			set out to out & "static texts: " & ((value of (every static text of w)) as text) & linefeed
		end try
		try
			repeat with b in (every button of w)
				set out to out & "  button name=[" & my attr(b, "name") & "] title=[" & my attr(b, "title") & "]" & linefeed
			end repeat
		end try
		try
			repeat with g in (every group of w)
				try
					repeat with b in (every button of g)
						set out to out & "  group button name=[" & my attr(b, "name") & "] title=[" & my attr(b, "title") & "]" & linefeed
					end repeat
				end try
			end repeat
		end try
	end tell
	try
		do shell script "cat >> " & quoted form of (folderPath & "/calibration-dump.txt") & " <<'EOF'
" & out & "
EOF"
	end try
end dumpWindow

on attr(el, which)
	tell application "System Events"
		set v to ""
		try
			if which is "name" then
				set v to (name of el) as text
			else
				set v to (title of el) as text
			end if
		end try
		return v
	end tell
end attr

-- Reads non-empty lines from a config file, or returns the default list.
on readConfigList(fileName, defaultList)
	set p to folderPath & "/" & fileName
	try
		set txt to (do shell script "cat " & quoted form of p)
		set out to {}
		repeat with ln in (paragraphs of txt)
			set s to (ln as text)
			if s is not "" then set end of out to s
		end repeat
		if (count of out) > 0 then return out
	end try
	return defaultList
end readConfigList

-- Returns "forever" / "once" / "diagnose", or a number of SECONDS.
on readDuration()
	set tok to "default"
	try
		set txt to (do shell script "cat " & quoted form of (folderPath & "/duration.txt"))
		set tok to (paragraph 1 of txt) as text
	end try
	if tok is "forever" then return "forever"
	if tok is "once" then return "once"
	if tok is "diagnose" then return "diagnose"
	if (tok is "default") or (tok is "") then
		set tok to readSetting("default_timeout", "30m")
	end if
	return parseDurationToSeconds(tok)
end readDuration

-- Parses "90s" / "30m" / "5h" / "30" (bare number = minutes) into seconds.
on parseDurationToSeconds(tok)
	try
		set tok to (do shell script "echo " & quoted form of tok & " | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]'")
	end try
	if tok is "" then return (defaultMinutes * 60)
	set mult to 60 -- default unit: minutes (backward compatible)
	set numPart to tok
	set lastChar to (text -1 thru -1 of tok)
	if lastChar is "s" then
		set mult to 1
		set numPart to (text 1 thru -2 of tok)
	else if lastChar is "m" then
		set mult to 60
		set numPart to (text 1 thru -2 of tok)
	else if lastChar is "h" then
		set mult to 3600
		set numPart to (text 1 thru -2 of tok)
	end if
	set n to 0
	try
		set n to numPart as number
	end try
	if n ≤ 0 then return (defaultMinutes * 60)
	return ((n * mult) as integer)
end parseDurationToSeconds

-- Seconds between scans, from timing.txt (fractions allowed). Default 1.
on readPollInterval()
	set n to 1
	try
		set n to (readSetting("poll_interval_seconds", "1")) as number
	end try
	if n ≤ 0 then set n to 1
	return n
end readPollInterval

-- Reads `key = value` from timing.txt (ignores # comments). Returns defaultVal
-- if absent. Trims surrounding whitespace.
on readSetting(key, defaultVal)
	try
		set v to (do shell script "grep -E '^[[:space:]]*" & key & "[[:space:]]*=' " & quoted form of (folderPath & "/timing.txt") & " | head -1 | sed -E 's/^[^=]*=[[:space:]]*//; s/[[:space:]]*$//'")
		if v is not "" then return v
	end try
	return defaultVal
end readSetting

-- Returns the folder containing this .app bundle, so the app works from any
-- location. Falls back to the folderPath literal if self-location fails.
on resolveFolderPath()
	try
		set appPosix to POSIX path of (path to me)
		-- appPosix ends with ".../claude-allow-clicker/ClaudeAllowClicker.app/".
		-- Strip the trailing slash, then dirname once -> the containing folder.
		return (do shell script "d=" & quoted form of appPosix & "; dirname \"${d%/}\"")
	on error
		return folderPath
	end try
end resolveFolderPath

on logLine(msg)
	try
		set stamp to (do shell script "date '+%Y-%m-%d %H:%M:%S'")
		do shell script "printf '%s %s\\n' " & quoted form of stamp & " " & quoted form of (msg as text) & " >> " & quoted form of (folderPath & "/clicker.log")
	end try
end logLine
