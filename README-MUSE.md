# Nuage Muse

A personal fork of [Nuage](https://github.com/lerboe/nuage-macos) (GPL-3.0) that logs what I play, skip, finish and Like to a local file, so my playlist assistant (Muse) gets exact listening data. Nothing is sent anywhere: the logger only writes a file on this Mac.

Nuage talks to SoundCloud's private web API. If SoundCloud changes it, the app may stop working. That is upstream's problem to fix; this fork doesn't try.

## What changed (branch `muse-event-logger`)

| Where | Change |
|---|---|
| `Nuage/Logging/EventLogger.swift` | New. Thread-safe, append-only JSONL writer on its own background queue. Every failure is ignored so playback never stops. |
| `Nuage/Audio/StreamPlayer.swift` | Log calls at the real transition points (see below), a 15 s heartbeat, and a `currentPosition` helper. `advanceForward()` now logs a skip and calls the original logic, now named `advanceToNextTrack()`. Natural track ends call a new `trackDidFinish()` instead, which logs completion. Internal pauses use `pausePlayback()`, so only real user pauses are logged. |
| `Nuage/Library.swift` | Logs `like`/`unlike`/`repost`/`unrepost` for tracks, after SoundCloud confirms the action. |
| `Nuage/AppDelegate.swift` | Logs `app_launch` and `app_quit`. The quit event is written before the app exits. |
| `Nuage/NuageApp.swift` | Playback menu item "Reveal Event Log in Finder". |
| `Nuage/Views/PlayerView.swift` | Picking a track in the queue calls the new `skip(to:)`, so leaving the current track is logged as a skip. |
| `Nuage.xcodeproj/project.pbxproj` | Minimum macOS lowered from 27.0 to 26.0 (my Mac runs 26.6). `Nuage/Logging` registered as an auto-synced folder. |
| `SoundCloud` (submodule) | Pinned to `3a91006` (2026-11-14), the newest commit that is published. Upstream `ccc251e` (2026-12-19) points to `35ec100`, which isn't on GitHub, so the app can't be checked out. When upstream publishes it, run `git submodule update --remote` or follow upstream's pin again. |
| `.github/workflows/build.yml` | Cloud build (no Xcode on this Mac). Builds an unsigned Release with `MACOSX_DEPLOYMENT_TARGET=26.0` applied to all targets, because the `DominantColors` package declares an older macOS but uses macOS 12 APIs. |
| `scripts/fetch-latest-build.sh` | Downloads the newest successful cloud build, ad-hoc signs it, and installs it. |

The bundle ID is unchanged (`ch.laurinbrandner.nuage`). Only the app's file name is different (`Nuage Muse.app`).

## The log

- Path: `~/Library/Application Support/NuageMuse/events-YYYY-MM-DD.jsonl`, one file per local calendar day.
- Tail today's log:

  ```bash
  tail -f ~/Library/Application\ Support/NuageMuse/events-$(date +%F).jsonl
  ```

- Or use Playback > Reveal Event Log in Finder.

### Schema

Every line is one JSON object. Numbers are seconds, rounded to 0.1. Missing values are `null`.

Every event has:

| Field | Meaning |
|---|---|
| `event` | Event type (below) |
| `ts` | ISO-8601 local time with UTC offset, e.g. `2026-12-20T19:31:04.512-05:00` |
| `session_id` | UUID, new on every app launch |

Track events (`track_*`, `seek`) also have `track_id`, `title`, `artist` (SoundCloud username), `duration_s`, `permalink_url`, `position_s`, `queue_index`, `queue_length`, `shuffle`, `repeat`, and `output` (`mac` or `sonos`).

| Event | When it fires | Extra fields |
|---|---|---|
| `app_launch` | App finished launching | `app_version` |
| `app_quit` | App about to quit | Track fields, `position_s` and `was_playing` if a track was loaded |
| `track_started` | A track starts loading for playback, including the next track after a skip or completion, and a repeat | `position_s` is the start position (usually 0) |
| `track_paused` | User paused (button, menu, media key, Dock) while playing | |
| `track_resumed` | User resumed the same track | |
| `track_skipped_next` | User left a track before its end | `trigger`: `next` (Next button, menu, media key, Dock), `new_selection` (user started a different track from a list), or `queue_selection` (user picked a track in the queue) |
| `track_skipped_previous` | User pressed Previous | `action`: `previous_track` (before 15 s, goes back) or `restart` (after 15 s, restarts this track) |
| `track_completed` | Track played to its natural end (on this Mac or on Sonos) | `position_s` is the final position |
| `seek` | User moved the playhead (slider release, ±15 s, Control Center scrubber) | `from_s`, `to_s` |
| `heartbeat` | Every 15 s while playing | `track_id`, `position_s` only |
| `like` / `unlike` | Track Like toggled, after SoundCloud accepted it | Track fields only |
| `repost` / `unrepost` | Track repost toggled, after SoundCloud accepted it | Track fields only |

What isn't known: the app doesn't track which playlist or page a queue came from, so there is no source field. `queue_index` and `queue_length` describe the queue instead. Playlist likes aren't logged. The heartbeat uses wall-clock time, so a long buffering stall shows up as repeated positions.

Never logged: credentials, tokens, cookies, request headers or anything from the network layer. The logger makes no network calls.

## Rebuild and reinstall after upstream updates

```bash
cd ~/Developer/nuage-macos
git fetch upstream
git merge upstream/main            # conflicts, if any, are in the files listed above
git submodule update --init        # check the pin is published (see the SoundCloud row)
git push                           # triggers the cloud build
gh run watch -R andrewbouras/nuage-macos   # wait for it
# Quit Nuage Muse, then:
scripts/fetch-latest-build.sh
```

Ad-hoc signing gives each build a new signature. macOS may therefore ask once per reinstall for the app to use its saved SoundCloud login in the Keychain. Allow it, or sign in again.

## Getting the log to Muse (proposal, not implemented)

| Option | How | Pros | Cons |
|---|---|---|---|
| **1. Attach from the folder (simplest)** | Attach `~/Library/Application Support/NuageMuse/` (or yesterday's file) when talking to Muse | Zero setup, nothing leaves the Mac unless you choose | Manual every day; easy to forget |
| **2. Daily copy to a folder Muse can read** | A small launchd job copies yesterday's file each morning into a folder you already sync (e.g. Syncthing to your own machines) | Automatic, stays on your own devices | One more background job to maintain; Muse must be able to read that folder |
| **3. Symlink into an existing synced folder** | Point a symlink at the log folder from a Syncthing folder | No copying | Syncthing doesn't follow symlinks, so it would need a real folder move plus a symlink back, which is more fragile |

Recommendation: start with option 1. Switch to option 2 if the daily step gets tedious. No option uploads to a third party.
