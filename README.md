# Corona

**Close the lid. Keep coding on Rex + Boxd.**

Corona is a native macOS 14+ menu-bar app and CLI modeled after [CloseTheLid](https://closethelid.app/), built specifically for a **Rex Multiplex + Boxd.sh** workflow.

Close your MacBook mid-task and Corona:
1. Detects the lid angle dropping below **45°** via the native Apple Silicon HID lid angle sensor (with a crash-safe IOKit `IORegisterForSystemPower` sleep gate — no `sudo` required).
2. Wakes your hibernating Boxd VM (`boxd-rex`) **in parallel** with discovering active Claude Code / Codex / Gemini / OpenCode panes in your local Rex server.
3. Gracefully pauses the local agent so its transcript flushes, captures a local Git anchor, and syncs uncommitted/untracked project files (strictly excluding `.env*` and `.gitignore` entries) plus the active `.jsonl` transcript to `boxd-rex`.
4. Resumes the exact same conversation inside **Rex Server on `boxd-rex`** (so you can even watch/control it from **Rex for iOS** while your MacBook sleeps).
5. Releases macOS sleep so your laptop sleeps normally.

Open your MacBook lid again (`> 60°` / wake) and Corona:
1. Flushes the remote agent cleanly on `boxd-rex`.
2. Commits cloud changes onto a safe `lid-handoff/<timestamp>` branch and fetches it locally — **never overwriting local edits** (fast-forwards automatically only if your local repo was untouched while away).
3. Pulls the updated transcript back, resumes the conversation in your local Rex pane, and immediately runs `boxd machine hibernate boxd-rex` to stop compute billing.

## Requirements

- macOS 14+ (Apple Silicon MacBook Pro/Air with HID lid angle sensor; manual **"Hand over now"** works on any Mac)
- [Rex](https://www.superlogical.com/rex/docs) installed locally (`/Applications/Rex.app`) and on your Boxd VM
- [Boxd CLI](https://boxd.sh) authenticated (`~/.local/bin/boxd`) with your cloud VM (default: `boxd-rex`)

## Quick Start

```bash
# 1. Build the CLI and menu-bar app
swift build -c release

# 2. Package Corona.app or a drag-to-Applications .dmg installer
./scripts/bundle-app.sh
./scripts/build-dmg.sh     # outputs dist/Corona-0.1.0-arm64.dmg

# 3. Verify your setup (add --fix to auto-register the Rex host & path-mirror symlink)
.build/release/corona doctor
.build/release/corona doctor --fix

# 4. Check live lid angle, VM status, and active local Rex agents
.build/release/corona angle
.build/release/corona status

# 5. Test handoff safely before closing your lid
.build/release/corona up --dry-run
.build/release/corona up
.build/release/corona down

# 6. Launch the menu-bar app
open dist/Corona.app
```

## Path-Mirror Symlink (Why Transcripts Resume Verbatim)

Claude Code encodes the absolute working directory into `~/.claude/projects/<encoded-cwd>/<uuid>.jsonl` and stores absolute paths inside every JSONL line.

Running `corona doctor --fix` (or running once on `boxd-rex`):

```bash
ssh boxd-rex.nyc.boxd 'sudo mkdir -p /Users && sudo ln -sfn "$HOME" /Users/$USER'
```

maps `/Users/<you>` to `/home/boxd` on Linux, so transcripts transfer verbatim with zero fragile JSON rewriting.

## Configuration

Config lives at `~/.config/corona/config.json` (run `corona config init` to create it):

```bash
corona config init
corona config show
corona config set vmName boxd-rex
corona config set rexHostLabel boxd-rex
corona config set sshHost boxd-rex.nyc.boxd
corona config set sleepMode hibernate   # or "pause" for sub-ms warm resume
corona config set closeAngleThreshold 45
corona config set openAngleThreshold 60
```

## Architecture

- `Sources/CoronaCore`: Shared Swift library (`LidAngleSensor`, `PowerSleepGate`, `RexClient`, `BoxdClient`, `GitSync`, `HandoffEngine`, `CoronaConfig`, `HandoffState`)
- `Sources/CoronaCLI`: `corona` command-line tool (`status`, `doctor`, `up`, `down`, `angle`, `config`)
- `Sources/CoronaApp`: Native SwiftUI `MenuBarExtra` menu-bar app
- `Tests/CoronaCoreTests`: Swift Testing unit tests for state machine, agent detection, rsync secret exclusions, and state persistence
