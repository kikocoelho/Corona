<p align="center">
  <img src="assets/logo.png" alt="Corona Logo" width="112" height="112" />
</p>

<h1 align="center">Corona</h1>

<p align="center">
  <strong>Close the lid. Keep coding on Rex + Boxd.</strong>
</p>

<p align="center">
  Native macOS 14+ menu-bar app &amp; CLI modeled after <a href="https://closethelid.app/">CloseTheLid</a>, built for a <strong>Rex Multiplex + Boxd.sh</strong> workflow.
</p>

---

<p align="center">
  <img src="assets/screenshot-main.png" alt="Corona menu-bar popover" width="340" />
  &nbsp;&nbsp;&nbsp;
  <img src="assets/screenshot-settings.png" alt="Corona settings and activity popover" width="340" />
</p>

## How It Works

Close your MacBook mid-task and **Corona**:

1. **Reads the native Apple Silicon lid angle sensor** (`IOHIDManager`) and triggers below **45°** — holding macOS sleep safely via `IORegisterForSystemPower` (up to ~25s, zero `sudo`, crash-safe).
2. **Skips idle prompts automatically** (configurable via *Only busy agents on lid close*) so `boxd-rex` stays hibernated when nothing is actively running.
3. **Wakes your hibernating Boxd VM (`boxd-rex`)** and discovers active **Claude Code**, **Antigravity CLI (`agy`)**, **Codex**, **Gemini CLI**, **OpenCode**, **Copilot**, or **Crush** panes inside your local Rex server.
4. **Syncs uncommitted & untracked files** via multiplexed SSH/`rsync` (strictly keeping `.env*` and `.gitignore` entries on your Mac) plus the active conversation transcript, pre-trusts the synced folder in remote `~/.claude.json`, and resumes the exact session inside **Rex Server on `boxd-rex`** — so you can even monitor or control it from **Rex for iOS** while your MacBook sleeps.
5. **Releases macOS sleep** so your MacBook sleeps normally while `boxd-rex` keeps coding.

Open your lid again (`> 60°` / wake) and **Corona**:

1. Flushes the remote agent cleanly on `boxd-rex`.
2. Commits cloud edits onto a dedicated `lid-handoff/<timestamp>` branch and fetches it locally — **never overwriting local edits** (fast-forwards automatically only if your local repo was untouched while away).
3. Pulls the updated transcript back, resumes locally in your Rex pane, and immediately runs `boxd machine hibernate boxd-rex` to stop compute billing.

## Requirements

- **macOS 14+** (Apple Silicon MacBook Pro/Air with HID lid angle sensor; manual **"Hand over now"** works on any Mac)
- **[Rex](https://www.superlogical.com/rex/docs)** installed locally (`/Applications/Rex.app`) and on your Boxd VM
- **[Boxd CLI](https://boxd.sh)** authenticated (`~/.local/bin/boxd`) with your cloud VM (default: `boxd-rex`)

## Quick Start

```bash
# 1. Build the CLI, menu-bar app, and drag-to-Applications .dmg installer
./scripts/build-dmg.sh     # outputs dist/Corona-0.1.0-arm64.dmg

# 2. Open the DMG, drag Corona.app to Applications, and run "Install CLI + Auto-Start.command"
open dist/Corona-0.1.0-arm64.dmg

# 3. Verify your setup (--fix auto-registers the Rex host & /Users/<you> symlink on boxd-rex)
corona doctor --fix

# 4. Check live lid angle, VM status, and active local Rex agents
corona angle
corona status

# 5. Test a round-trip from the terminal before testing with your lid
corona up --dry-run
corona up
corona down
```

## Path-Mirror Symlink (Why Transcripts Resume Verbatim)

Claude Code encodes the absolute working directory into `~/.claude/projects/<encoded-cwd>/<uuid>.jsonl` and stores absolute paths inside every JSONL line.

Running `corona doctor --fix` (or running once on `boxd-rex`):

```bash
ssh boxd-rex.nyc.boxd 'sudo mkdir -p /Users && sudo ln -sfn "$HOME" /Users/$USER'
```

maps `/Users/<you>` to `/home/boxd` on Linux so transcripts transfer verbatim with zero fragile JSON rewriting.

## Configuration

Config lives at `~/.config/corona/config.json` (also accessible from the gear icon inside the menu-bar popover):

```bash
corona config init
corona config show
corona config set vmName boxd-rex
corona config set rexHostLabel boxd-rex
corona config set sshHost boxd-rex.nyc.boxd
corona config set sleepMode hibernate          # or "pause" for sub-ms warm resume
corona config set onlyHandOffBusyAgents true   # skip idle prompts on lid close
corona config set closeAngleThreshold 45
corona config set openAngleThreshold 60
```

## Architecture

- `Sources/CoronaCore` — Shared Swift library (`LidAngleSensor`, `PowerSleepGate`, `RexClient`, `BoxdClient`, `GitSync`, `HandoffEngine`, `CoronaConfig`, `HandoffState`)
- `Sources/CoronaCLI` — `corona` command-line tool (`status`, `doctor`, `up`, `down`, `angle`, `config`)
- `Sources/CoronaApp` — Native SwiftUI `MenuBarExtra` app with custom Retina crown menu-bar icon and `LaunchAgent` auto-start
- `Tests/CoronaCoreTests` — Swift Testing unit tests (`swift test`)
- `scripts/` — `make-icon.swift`, `bundle-app.sh`, `build-dmg.sh`
