# Offline Visit Logger

An offline-first Flutter app for field agents to log shop visits, review today's visits, and trust that nothing is lost when signal drops. Visits are persisted locally first and synchronized automatically with exponential backoff and idempotent retries.

## Run it

```bash
flutter pub get && flutter run
```

> **Windows / PowerShell note:** In Windows PowerShell 5.1, run `flutter pub get; flutter run`.
>
> **Platform target:** Developed and targeted for an **Android emulator on Windows**. iOS was not tested because Xcode/macOS is unavailable on Windows.
>
> **Verification status:** End-to-end manual verification on the Android emulator is **TODO** (not yet run).

## Run the tests

```bash
flutter analyze
flutter test
```

*(Note: Running `flutter analyze` and `flutter test` after Phase 4 UI changes is **TODO** until executed locally.)*

## How to simulate offline

Use the **Simulate offline** switch at the top of the **Today's Visits** screen:
- Turning it **ON** flips `FakeApi.forceOffline = true`, preventing automatic syncs so newly logged visits remain visibly **Pending** (and manual **Sync now** triggers a simulated failure with retry scheduling).
- Turning it **OFF** restores simulated connectivity and immediately triggers a sync pass.

You can also toggle airplane mode or Wi-Fi on the Android emulator.

## Architecture

The app separates domain rules, storage, sync logic, state, and UI:
- `lib/domain/visit.dart` — immutable `Visit` model, `VisitOutcome` / `SyncStatus` enums, input validation, and `isToday(now)`.
- `lib/data/visit_repository.dart` — abstract `VisitRepository` + `SharedPreferencesVisitRepository` with serialized `Future`-queue writes and corrupt-JSON backup recovery.
- `lib/sync/sync_transport.dart` & `lib/sync/fake_api.dart` — `SyncTransport` interface and `FakeApi` stub (configurable latency, failure rate, `forceOffline`, in-memory `Set<String>` idempotency).
- `lib/sync/sync_engine.dart` — pure Dart sync engine with injected clock, `Random`, backoff config (`2s` base, `60s` cap, `0.2` jitter), single in-flight lock, and startup recovery.
- `lib/state/visit_controller.dart` — `ChangeNotifier` managing today's list, total unsynced count, local-first save, `connectivity_plus` listener, and earliest-`nextRetryAt` retry `Timer`.
- `lib/ui/` — Material 3 `TodayScreen`, `LogVisitScreen`, `VisitTile`, and `SyncBadge`.

**Sync state machine:** `pending` -> `syncing` -> `synced` or `failed` (schedules `nextRetryAt` with exponential backoff + jitter). On startup, any visit left in `syncing` is reset to `pending` before syncing.

## Key decisions and trade-offs

- **Local-first writes:** `VisitController.logVisit` writes to `VisitRepository` and updates the UI before any network attempt runs, so the form never blocks on connectivity.
- **Minimal state management:** Uses Flutter's built-in `ChangeNotifier` + `ListenableBuilder` rather than adding Riverpod/Bloc.
- **Dependency-injected `SyncEngine`:** Pure Dart with injected clock and `Random` so all retry/backoff/concurrency tests run deterministically with zero real timers.
- **Corrupt JSON safety:** Unparseable stored JSON never crashes reads and is backed up to `offline_visit_logger.visits.v1.corrupt_backup` before any later write updates the main key.

## Assumptions

- Manual **Sync now** passes `ignoreBackoff: true` so a field agent in good signal can retry `failed` visits immediately without waiting up to 60 seconds.
- `SyncEngine` syncs **all** unsynced visits across all dates (so yesterday's unsynced visits are never stranded), while Today's screen displays today's local calendar day and the banner shows the total unsynced count.
- `FakeApi` deduplication uses an in-memory `Set<String>` and therefore resets on app restart (real backend idempotency would persist keys server-side).
- `connectivity_plus` reports network interface state rather than actual internet reachability; failed requests are therefore treated identically to offline (marked `failed` with backoff).

## What I'd do next

1. Replace `SharedPreferencesVisitRepository` with SQLite (`sqflite` or `drift`) for indexed queries and incremental row updates.
2. Add optional shop-front photo capture (`image_picker` saved to app documents directory and queued for upload).
3. Add pull/conflict resolution and persistent server-side idempotency against a real API.
4. Run full manual and integration tests on a physical Android device and iOS Simulator (**TODO**).

## ONE thing I'd change

Replace `shared_preferences` with SQLite (`sqflite` or `drift`). Right now the entire visit list is serialized and rewritten under a single JSON key on every save or sync-status update, which is simple for a 60-minute prototype behind `VisitRepository` but won't scale to thousands of visits or support partial queries.

## AI usage

Built with **Antigravity**; I reviewed every change, guided architectural decisions, and ran every command and test myself.

## Screen recording

- **TODO:** `[Screen recording link placeholder — add after Android emulator verification]`

## Development log

See [docs/DEVLOG.md](docs/DEVLOG.md) for issues, lints, and fixes recorded during development.
