# Offline Visit Logger

A Flutter app for field agents who visit small shops and often have no
signal. Log a visit (shop name, outcome, note), see today's visits, and
trust nothing is lost: visits are saved on the phone first and synced
to a fake API in the background, with retries when it fails.

## Run it

    flutter run

No backend or API key is needed: sync goes to an in-app fake API.
Connect an Android device or start an emulator first (`flutter devices`).

Tested on a physical Android phone (Android 15) from Windows. iOS was
not tested (no Mac). Requires Flutter 3.44+ and JDK 17 for the Android build.

## Tests

    flutter analyze
    flutter test

16 tests: repository (persistence, restart, concurrent writes, stuck-sync
reset, corrupt JSON handling, validation), sync engine (success, failure,
backoff, not retried before nextRetryAt, duplicate send, startup recovery,
concurrent runs, no data loss), and one widget test that logs a visit and
sees it Pending.

## Simulating offline

Use the "Simulate offline" switch on the Today screen. While it is on,
sends fail as if there were no network.

Offline can also be tested for real by turning off mobile data/Wi-Fi.
The two are independent: with Simulate offline on, nothing syncs even
if the internet works (useful for testing). A visit syncs only when the
network is up and the switch is off.

## What I verified on the phone

- Online: a logged visit becomes Synced.
- Offline (switch on): a logged visit is saved and shows Pending, and the
  banner shows the unsynced count.
- Tapping Sync now while still offline forces an attempt: the visit
  shows "Failed - will retry" with Attempts: 1 and the reason.
- Switching offline off: the visit syncs automatically and shows Synced.
- Empty shop name: Save Visit stays disabled.
- Earlier visits remain after reopening the app.
- Real offline (mobile data off, switch off): a logged visit stays
  Pending, and after a full close and reopen it is still there. Turning
  data back on syncs it automatically.
- Backoff growth over many attempts is covered by unit tests, not
  watched on the device.

## Architecture

- `domain/`: Visit model, outcomes, SyncStatus, validation, isToday.
- `data/`: VisitRepository interface + SharedPreferences implementation
  (one versioned JSON key, writes serialized through a Future queue).
- `sync/`: SyncTransport interface, FakeApi (latency, failure rate,
  offline flag, dedupe by visit id), SyncEngine (pure Dart, injected
  clock/random for tests).
- `state/`: VisitController (ChangeNotifier) wires the engine,
  connectivity, retry timer and UI.
- `ui/`: Today screen and Log Visit screen.

Sync states: pending -> syncing -> synced, or failed -> (backoff) -> retry.
Backoff is 2s doubling to a 60s cap, plus jitter.

## Decisions

- Local-first: save to the phone, then sync. The UI never waits on the network.
- Device-generated UUID per visit, used as an idempotency key so a retry
  after a lost response cannot create duplicates.
- Visits stuck in "syncing" (app killed mid-send) reset to Pending on start.
- One sync run at a time (in-flight lock).
- The engine syncs all unsynced visits, not just today's.

## Assumptions

- Sync now ignores backoff and forces an attempt.
- The fake API's duplicate check is in memory, so it resets on restart.
- connectivity_plus reports network interfaces, not real internet, so any
  failed send is treated as offline.

## What I'd do next

- Photo of the shop front with each visit (stretch, not built).
- Show "Still offline" instead of "Failed" when Sync now is tapped with no signal.
- Distinguish "Offline (simulated)" vs "Offline (no network)" in the status subtitle.
- A real backend and authentication.
- Optional contact name and number per visit (would need privacy handling).

## One thing I'd change

Replace shared_preferences with SQLite (drift or sqflite). It rewrites the
whole visit list on every save, which will not scale to thousands of visits.
A database allows incremental writes and queries.

## How I used the coding agent

I used Antigravity (not Codex). I had it propose a plan, challenged it,
then built in phases (domain/storage, sync engine, UI), running analyze,
tests and builds myself. It planned React Native but started a Flutter
scaffold, so I redirected and had it redo the plan in Flutter. A lint
fix introduced a compile error, which I caught by running both analyze
and test. I also removed the default counter test and stopped editor
files being committed. See docs/DEVLOG.md.

## Scope

Core is complete. Not built: shop-front photo. Not tested: iOS.

Known quirk: tapping Sync now while offline records a failed attempt
(with backoff) instead of just saying "still offline".

## Screen recording

Not recorded.

## Development log

See [docs/DEVLOG.md](docs/DEVLOG.md).
