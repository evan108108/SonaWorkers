# SonaWorkers

A native macOS app that manages multiple [Claude Code](https://docs.anthropic.com/en/docs/claude-code) worker sessions in embedded terminal views. Workers run autonomously, processing events pushed via MCP channel servers.

![SonaWorkers Screenshot](screenshot.png)

## Features

- **Multi-worker management** — sidebar with live status indicators, add/remove workers on the fly
- **Embedded terminals** — each worker runs in its own PTY via [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)
- **Persistent sessions** — switching between workers doesn't destroy their terminal state
- **Auto-restart** — crashed workers automatically restart after 3 seconds
- **Context limit watchdog** — detects "Context limit reached" and auto-sends `/compact`
- **Health polling** — syncs worker status from an external health endpoint
- **Auto-confirm prompts** — bypasses development channel and workspace trust prompts on startup

## Requirements

- macOS 14+
- [Claude Code CLI](https://docs.anthropic.com/en/docs/claude-code) installed
- Swift 5.9+

## Build

```bash
swift build -c release
```

The binary will be at `.build/release/SonaWorkers`.

## Install

```bash
# Build and copy to your bin directory
swift build -c release
cp .build/release/SonaWorkers ~/bin/SonaWorkers

# Optionally copy the icon next to the binary
cp SonaWorkers.icns ~/bin/SonaWorkers.icns
```

## Configuration

All configuration is via environment variables. Set them in your shell, launchd plist, or wrapper script.

| Variable | Default | Description |
|----------|---------|-------------|
| `SONA_CLAUDE_BINARY` | Auto-detected from PATH | Path to the Claude Code binary |
| `SONA_WORKING_DIR` | `$HOME` | Working directory for worker sessions |
| `SONA_CHANNEL_SERVER` | _(none)_ | MCP channel server name (e.g., `convex-bridge`) |
| `SONA_HEALTH_ENDPOINT` | _(none)_ | URL for health polling (e.g., `http://localhost:3211/api/worker/status`) |
| `SONA_WORKER_COUNT` | `2` | Number of workers to start on launch |
| `SONA_SKIP_PERMISSIONS` | `1` | Set to `0` to disable `--dangerously-skip-permissions` |
| `SONA_EXTRA_ENV` | _(none)_ | Comma-separated `KEY=VALUE` pairs to pass to workers |
| `CLAUDE_CODE_AUTO_COMPACT_WINDOW` | _(none)_ | Context window size for auto-compact (e.g., `1000000`) |

### Example: Basic setup (no channels)

```bash
# Just run Claude Code workers with auto-restart
SONA_WORKING_DIR=~/projects/myapp SonaWorkers
```

### Example: With MCP channel server

```bash
# Workers receive events via a channel MCP server
SONA_CHANNEL_SERVER=my-channel \
SONA_HEALTH_ENDPOINT=http://localhost:3211/api/worker/status \
SONA_WORKER_COUNT=3 \
CLAUDE_CODE_AUTO_COMPACT_WINDOW=1000000 \
SonaWorkers
```

### Example: launchd auto-start

Create `~/Library/LaunchAgents/com.sona.workers.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.sona.workers</string>
    <key>ProgramArguments</key>
    <array>
        <string>/Users/you/bin/SonaWorkers</string>
    </array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>SONA_WORKING_DIR</key>
        <string>/Users/you/projects</string>
        <key>SONA_CHANNEL_SERVER</key>
        <string>my-channel</string>
        <key>SONA_WORKER_COUNT</key>
        <string>2</string>
    </dict>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ThrottleInterval</key>
    <integer>30</integer>
</dict>
</plist>
```

Load it:
```bash
launchctl load ~/Library/LaunchAgents/com.sona.workers.plist
```

## How It Works

Each worker is a real Claude Code CLI session running in a PTY. The app:

1. Spawns `claude` (or your configured binary) with optional flags
2. If a channel server is configured, enables development channels and auto-confirms prompts
3. Monitors each worker's terminal for context limit messages
4. Polls an optional health endpoint to sync status indicators
5. Auto-restarts workers that crash or exit

Workers are fully independent — each has its own context window, tools, and MCP servers. Switching between workers in the sidebar just toggles visibility; all terminals stay alive.

## Channel Architecture

SonaWorkers is designed to work with MCP channel servers that push events into Claude Code sessions. The typical architecture:

```
Event Source → Backend Queue → Channel MCP Server → Claude Code Worker
                                                   ↓
                                              Processes event
                                                   ↓
                                           Calls completion tool
```

The channel server connects to your backend, claims events, and pushes them into the worker via `notifications/claude/channel`. The worker processes each event and calls back via MCP tools.

See the [Claude Code Channels docs](https://docs.anthropic.com/en/docs/claude-code/channels) for more on building channel servers.

## License

MIT
