import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:offline_visit_logger/data/visit_repository.dart';
import 'package:offline_visit_logger/domain/visit.dart';
import 'package:offline_visit_logger/sync/fake_api.dart';
import 'package:offline_visit_logger/sync/sync_engine.dart';
import 'package:offline_visit_logger/sync/sync_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingTransport implements SyncTransport {
  _RecordingTransport({this.onSend});

  final Future<void> Function(Visit visit)? onSend;
  final List<String> sentVisitIds = <String>[];

  @override
  Future<void> send(Visit visit) async {
    sentVisitIds.add(visit.id);
    if (onSend != null) {
      await onSend!(visit);
    }
  }
}

void main() {
  late SharedPreferencesVisitRepository repo;
  late DateTime fakeNow;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    repo = SharedPreferencesVisitRepository(prefs);
    fakeNow = DateTime.utc(2026, 12, 18, 10, 0, 0);
  });

  SyncEngine buildEngine(
    SyncTransport transport, {
    BackoffConfig backoffConfig = const BackoffConfig(),
    int seed = 42,
  }) {
    return SyncEngine(
      repository: repo,
      transport: transport,
      clock: () => fakeNow,
      random: Random(seed),
      backoffConfig: backoffConfig,
    );
  }

  group('SyncEngine', () {
    test('success marks pending visit synced and clears error/retry', () async {
      final api = FakeApi(
        minLatency: Duration.zero,
        maxLatency: Duration.zero,
        random: Random(1),
      );
      final engine = buildEngine(api);

      final visit = Visit.createNew(
        id: 'v-success',
        shopName: 'Green Grocer',
        outcome: VisitOutcome.saleMade,
        createdAt: fakeNow,
      ).copyWith(
        syncStatus: SyncStatus.failed,
        attempts: 1,
        lastError: 'Previous timeout',
        nextRetryAt: fakeNow,
      );
      await repo.saveNew(visit);

      final result = await engine.sync();

      expect(result.attempted, 1);
      expect(result.succeeded, 1);
      expect(result.failed, 0);
      expect(result.skippedDueToLock, isFalse);

      final stored = (await repo.getAll()).single;
      expect(stored.syncStatus, SyncStatus.synced);
      expect(stored.attempts, 1);
      expect(stored.lastError, isNull);
      expect(stored.nextRetryAt, isNull);
      expect(api.receivedIds, contains('v-success'));
    });

    test(
      'failure increments attempts and schedules exponential backoff capped at 60s plus jitter',
      () async {
        final api = FakeApi(
          minLatency: Duration.zero,
          maxLatency: Duration.zero,
          forceOffline: true,
          random: Random(7),
        );
        final engine = buildEngine(api, seed: 42);

        final visit = Visit.createNew(
          id: 'v-backoff',
          shopName: 'Hilltop Mart',
          outcome: VisitOutcome.followUpNeeded,
          createdAt: fakeNow,
        );
        await repo.saveNew(visit);

        final observedDelays = <Duration>[];

        // Simulate 7 consecutive failures (2s, 4s, 8s, 16s, 32s, 60s, 60s + <=20% jitter).
        for (var attempt = 1; attempt <= 7; attempt++) {
          final beforeAttempt = fakeNow;
          final result = await engine.sync();
          expect(result.failed, 1);

          final stored = (await repo.getAll()).single;
          expect(stored.syncStatus, SyncStatus.failed);
          expect(stored.attempts, attempt);
          expect(stored.lastError, isNotNull);
          expect(stored.nextRetryAt, isNotNull);

          final delay = stored.nextRetryAt!.difference(beforeAttempt);
          observedDelays.add(delay);

          // Advance fake clock exactly to nextRetryAt for the next attempt.
          fakeNow = stored.nextRetryAt!;
        }

        // Expected clamped base delays: 2s, 4s, 8s, 16s, 32s, 60s, 60s (with up to 20% jitter).
        const expectedBasesSec = <int>[2, 4, 8, 16, 32, 60, 60];
        for (var i = 0; i < expectedBasesSec.length; i++) {
          final minMs = expectedBasesSec[i] * 1000;
          final maxMs = (minMs * 1.2).round();
          expect(observedDelays[i].inMilliseconds, greaterThanOrEqualTo(minMs));
          expect(observedDelays[i].inMilliseconds, lessThanOrEqualTo(maxMs));
        }
      },
    );

    test(
      'does not retry failed visit before nextRetryAt, but retries at/after nextRetryAt',
      () async {
        final api = FakeApi(
          minLatency: Duration.zero,
          maxLatency: Duration.zero,
          forceOffline: true,
        );
        final engine = buildEngine(api);

        final visit = Visit.createNew(
          id: 'v-gate',
          shopName: 'River Side Shop',
          outcome: VisitOutcome.notInterested,
          createdAt: fakeNow,
        );
        await repo.saveNew(visit);

        await engine.sync();
        final afterFail = (await repo.getAll()).single;
        final retryAt = afterFail.nextRetryAt!;

        // Go online, but advance clock to 1ms BEFORE nextRetryAt.
        api.forceOffline = false;
        fakeNow = retryAt.subtract(const Duration(milliseconds: 1));
        final earlyResult = await engine.sync();

        expect(earlyResult.attempted, 0);
        expect(api.receivedIds, isEmpty);
        expect((await repo.getAll()).single.syncStatus, SyncStatus.failed);

        // Advance clock to nextRetryAt -> retry now executes.
        fakeNow = retryAt;
        final dueResult = await engine.sync();

        expect(dueResult.attempted, 1);
        expect(dueResult.succeeded, 1);
        expect((await repo.getAll()).single.syncStatus, SyncStatus.synced);
        expect(api.receivedIds, equals(<String>{'v-gate'}));
      },
    );

    test('duplicate send is idempotent and does not duplicate records in FakeApi', () async {
      final api = FakeApi(
        minLatency: Duration.zero,
        maxLatency: Duration.zero,
      );
      final engine = buildEngine(api);

      final visit = Visit.createNew(
        id: 'v-idempotent',
        shopName: 'Metro Mart',
        outcome: VisitOutcome.saleMade,
        createdAt: fakeNow,
      );
      await repo.saveNew(visit);

      // First send succeeds on the server.
      await engine.sync();
      expect(api.receivedIds, equals(<String>{'v-idempotent'}));

      // Simulate a lost response where local state fell back to pending and retries.
      final stored = (await repo.getAll()).single;
      await repo.update(stored.copyWith(syncStatus: SyncStatus.pending));

      final retryResult = await engine.sync();
      expect(retryResult.succeeded, 1);
      expect(api.receivedIds, equals(<String>{'v-idempotent'}));
      expect(api.receivedIds, hasLength(1));
    });

    test('recoverStuckSyncing resets stuck syncing visits and syncs them', () async {
      final api = FakeApi(
        minLatency: Duration.zero,
        maxLatency: Duration.zero,
      );
      final engine = buildEngine(api);

      final stuckVisit = Visit.createNew(
        id: 'v-stuck',
        shopName: 'Central Kiosk',
        outcome: VisitOutcome.shopClosed,
        createdAt: fakeNow,
      ).copyWith(syncStatus: SyncStatus.syncing);
      await repo.saveNew(stuckVisit);

      // Before recovery, sync() skips stuck 'syncing' visits.
      final beforeRecovery = await engine.sync();
      expect(beforeRecovery.attempted, 0);
      expect(api.receivedIds, isEmpty);

      // Startup recovery resets it to pending, then sync() uploads it.
      final resetCount = await engine.recoverStuckSyncing();
      expect(resetCount, 1);

      final afterRecovery = await engine.sync();
      expect(afterRecovery.attempted, 1);
      expect(afterRecovery.succeeded, 1);
      expect((await repo.getAll()).single.syncStatus, SyncStatus.synced);
    });

    test('concurrent sync() calls are blocked by single in-flight lock', () async {
      final sendStarted = Completer<void>();
      final allowFinish = Completer<void>();
      final transport = _RecordingTransport(
        onSend: (_) async {
          sendStarted.complete();
          await allowFinish.future;
        },
      );
      final engine = buildEngine(transport);

      await repo.saveNew(
        Visit.createNew(
          id: 'v-concurrent',
          shopName: 'Lock Test Shop',
          outcome: VisitOutcome.saleMade,
          createdAt: fakeNow,
        ),
      );

      final firstRun = engine.sync();
      await sendStarted.future;

      final secondRun = await engine.sync();
      expect(secondRun.skippedDueToLock, isTrue);
      expect(secondRun.attempted, 0);
      expect(engine.isSyncing, isTrue);

      allowFinish.complete();
      final firstResult = await firstRun;

      expect(firstResult.skippedDueToLock, isFalse);
      expect(firstResult.succeeded, 1);
      expect(transport.sentVisitIds, equals(<String>['v-concurrent']));
      expect(engine.isSyncing, isFalse);
    });

    test(
      'repeated failures never lose data and syncs unsynced visits from prior days',
      () async {
        final api = FakeApi(
          minLatency: Duration.zero,
          maxLatency: Duration.zero,
          forceOffline: true,
        );
        final engine = buildEngine(api);

        final yesterdaysVisit = Visit.createNew(
          id: 'v-yesterday',
          shopName: 'Old Town Bakery',
          outcome: VisitOutcome.saleMade,
          note: 'Standing order',
          createdAt: fakeNow.subtract(const Duration(days: 1)),
        );
        await repo.saveNew(yesterdaysVisit);

        for (var i = 0; i < 3; i++) {
          await engine.sync();
          final failed = (await repo.getAll()).single;
          fakeNow = failed.nextRetryAt!;
        }

        final afterFailures = await repo.getAll();
        expect(afterFailures, hasLength(1));
        expect(afterFailures.single.shopName, 'Old Town Bakery');
        expect(afterFailures.single.note, 'Standing order');
        expect(afterFailures.single.outcome, VisitOutcome.saleMade);
        expect(afterFailures.single.attempts, 3);
        expect(afterFailures.single.syncStatus, SyncStatus.failed);

        api.forceOffline = false;
        final recovered = await engine.sync();
        expect(recovered.succeeded, 1);
        expect((await repo.getAll()).single.syncStatus, SyncStatus.synced);
      },
    );
  });
}
