# Claude Code Allow Clicker for Mac

Automatically clicks **"Allow once"** on the macOS notification banners that Claude
(Claude Code) shows when it asks for permission — so a long routine doesn't stall waiting
for you to approve prompts, even when Bypass/Auto mode still lets some through.

It only ever acts on **Claude's own** notifications, only ever **approves** them, and
never brings a window into focus.

> **macOS only.** It's a small AppleScript app that uses the macOS Accessibility API —
> there's no Windows/Linux equivalent. Built and tested on macOS 12 (Monterey); it uses
> only tools that ship with macOS (no Xcode needed).

## How it works (short version)

- It's a tiny standalone app, **`ClaudeAllowClicker.app`**, with its own Accessibility
  permission. It has to be a separate app because the part of Claude that runs routines
  can't be granted that permission on macOS 12.
- The "Allow once" on these banners isn't a normal button — macOS exposes it as a hidden
  **action** on the notification. The app finds that action and triggers it. (It does
  **not** use screen coordinates, so it doesn't depend on your screen size or layout.)
- It **polls** (about once a second) and approves any Claude notification it sees, so it
  **must be running when the notification appears**. You start it for a stretch of time;
  it isn't an always-on service.

## Install

```bash
git clone https://github.com/YesThats3DPrinted/claude-code-allow-clicker-for-mac.git
cd claude-code-allow-clicker-for-mac
```

A prebuilt `ClaudeAllowClicker.app` is included. If macOS distrusts the bundled one, or
you just prefer to build it yourself, run:

```bash
./build.sh        # rebuilds the app from source using only built-in macOS tools
```

Then grant it permission **once**:

1. **System Settings → Privacy & Security → Accessibility** → enable **ClaudeAllowClicker**
   (if it isn't listed, open the folder in Finder and drag the app into the list).
2. Set Claude's notification style to **Alerts** so banners wait on screen instead of
   vanishing: **System Settings → Notifications → Claude → Alerts**.
3. Confirm setup: `./claude-allow-clicker.sh check`

> Rebuilding the app resets its Accessibility grant, so only run `./build.sh` when you
> change the code — then re-enable it in Accessibility.

## Use

Run the control script from inside the folder:

```bash
./claude-allow-clicker.sh run-for        # watch for the default time (30 min), then quit
./claude-allow-clicker.sh run-for 90s    # 90 seconds
./claude-allow-clicker.sh run-for 45m    # 45 minutes
./claude-allow-clicker.sh run-for 5h     # 5 hours
./claude-allow-clicker.sh start          # watch indefinitely, until you stop it
./claude-allow-clicker.sh stop           # stop watching
./claude-allow-clicker.sh status         # is it running?
./claude-allow-clicker.sh once           # one approval pass (for testing)
./claude-allow-clicker.sh check          # confirm the macOS permission is granted
./claude-allow-clicker.sh logs           # recent activity
```

Time formats: `90s`, `30m`, `5h`, or a bare number (= minutes).

## Using it inside a routine

Because it has to be running *when* a prompt appears, start it **first** and stop it
**last** in your routine or script:

```bash
CLICKER="/path/to/claude-code-allow-clicker-for-mac/claude-allow-clicker.sh"

"$CLICKER" run-for 1h &    # very first step; & lets the routine continue, 1h is a crash backstop

# … your routine does its work …

"$CLICKER" stop            # very last step (run it even if earlier steps failed)
```

## Settings (`timing.txt` — read at runtime, no rebuild needed)

- **`poll_interval_seconds`** — how often it checks (default `1`). Lower = approves sooner
  but uses more CPU; below ~1s gives little benefit (each scan itself takes ~1–2s).
- **`default_timeout`** — how long `run-for` runs when you give no time (default `30m`).

What counts as a "Claude" banner and which button to approve live in `markers.txt`,
`allow-labels.txt`, and `processes.txt` — these rarely need touching.

## Safety note

While running, it approves **any** permission Claude asks for during that window. It's
limited to Claude's own notifications and only ever presses "Allow once", but within that
it doesn't second-guess what's being approved — so only run it for routines you trust.

## License

[MIT](LICENSE)
