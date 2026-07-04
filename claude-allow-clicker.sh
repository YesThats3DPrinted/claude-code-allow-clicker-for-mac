#!/usr/bin/env bash
#
# claude-allow-clicker.sh
# Control wrapper for ClaudeAllowClicker.app — the helper that auto-clicks
# "Allow" on Claude permission notification banners (macOS).
#
# The actual work is done by ClaudeAllowClicker.app (a tiny standalone app that
# has its OWN Accessibility permission — required because the claude-code bundle
# can't be granted Accessibility on macOS 12). This script just launches/stops it
# and sets how long it should run.
#
# Subcommands:
#   run-for <minutes>   Watch for N minutes, then quit. Routine use:
#                         claude-allow-clicker.sh run-for 15
#   start               Watch indefinitely until `stop`.
#   stop                Quit the watcher.
#   status              Is the watcher running?
#   once                Single scan-and-click pass (testing).
#   check               Launch once and report whether Accessibility is granted.
#   logs                Show the recent log.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$SCRIPT_DIR/ClaudeAllowClicker.app"
BUNDLE_ID="com.yesthats3dprinted.claudeallowclicker"
DURATION_FILE="$SCRIPT_DIR/duration.txt"
LOG_FILE="$SCRIPT_DIR/clicker.log"

app_running() { pgrep -f "ClaudeAllowClicker.app/Contents/MacOS/applet" >/dev/null 2>&1; }

launch() {           # $1 = duration token (minutes | forever | once)
  printf '%s\n' "$1" > "$DURATION_FILE"
  open "$APP"
}

cmd="${1:-}"
case "$cmd" in
  run-for)
    # Duration token: bare number = minutes; or 90s / 30m / 5h; or omit for the
    # default_timeout in timing.txt (30m). "forever" also accepted.
    dur="${2:-default}"
    if app_running; then echo "Already watching; stop it first if you want to restart."; exit 0; fi
    launch "$dur"
    if [ "$dur" = "default" ]; then
      echo "Watching for the default time (see timing.txt). It will quit on its own."
    else
      echo "Watching for: $dur. It will quit on its own."
    fi
    ;;
  start)
    if app_running; then echo "Already running."; exit 0; fi
    launch "forever"
    echo "Started (watching until you run: $0 stop)."
    ;;
  stop)
    if app_running; then
      osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1
      sleep 1
      app_running && pkill -f "ClaudeAllowClicker.app/Contents/MacOS/applet"
      echo "Stopped."
    else
      echo "Not running."
    fi
    ;;
  status)
    if app_running; then echo "Running."; else echo "Not running."; fi
    ;;
  once)
    : > "$LOG_FILE"
    launch "once"
    sleep 9
    echo "--- result ---"
    grep "once:" "$LOG_FILE" 2>/dev/null || echo "(no result logged; check $LOG_FILE)"
    ;;
  check)
    : > "$LOG_FILE"
    launch "once"
    sleep 9
    if grep -q "UI elements enabled = true" "$LOG_FILE" 2>/dev/null; then
      echo "OK: Accessibility granted to ClaudeAllowClicker.app."
    else
      echo "NOT GRANTED: enable ClaudeAllowClicker in System Settings > Privacy &"
      echo "Security > Accessibility, then run this again. Log says:"
      grep -E "UI elements enabled|ERROR" "$LOG_FILE" 2>/dev/null | tail -2
    fi
    ;;
  diagnose)
    : > "$LOG_FILE"
    launch "diagnose"
    sleep 12
    echo "--- diagnose written to calibration-dump.txt ---"
    ;;
  logs)
    tail -n 20 "$LOG_FILE" 2>/dev/null || echo "(no log yet)"
    ;;
  *)
    cat <<EOF
Usage: $(basename "$0") <command>

  run-for [time]      Watch then quit. time = 90s / 30m / 5h, or a bare number
                      (minutes), or omit to use default_timeout from timing.txt.
  start               Watch indefinitely (until 'stop')
  stop                Quit the watcher
  status              Is it running?
  once                Single scan-and-click pass (testing)
  check               Report whether Accessibility is granted
  diagnose            Dump notification UI tree to calibration-dump.txt
  logs                Show recent log lines

Timing (poll interval, default timeout) is in timing.txt — edit freely, no rebuild.
EOF
    exit 1
    ;;
esac
