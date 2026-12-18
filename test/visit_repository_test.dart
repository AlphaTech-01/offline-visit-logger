import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:offline_visit_logger/data/visit_repository.dart';
import 'package:offline_visit_logger/domain/visit.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('SharedPreferencesVisitRepository', () {
    test('saves a new visit locally as pending and reads it back', () async {
      final prefs = await SharedPreferences.getInstance();
      final repo = SharedPreferencesVisitRepository(prefs);

      final visit = Visit.createNew(
        id: 'visit-1',
        shopName: '  Corner Grocery  ',
        outcome: VisitOutcome.saleMade,
        note: '  Bought 3 cartons  ',
        createdAt: DateTime.utc(2026, 12, 18, 8, 30),
      );

      await repo.saveNew(visit);
      final loaded = await repo.getAll();

      expect(loaded, hasLength(1));
      expect(loaded.first.id, 'visit-1');
      expect(loaded.first.shopName, 'Corner Grocery');
      expect(loaded.first.note, 'Bought 3 cartons');
      expect(loaded.first.outcome, VisitOutcome.saleMade);
      expect(loaded.first.syncStatus, SyncStatus.pending);
      expect(loaded.first.attempts, 0);
      expect(loaded.first.createdAt.isUtc, isTrue);
    });

    test('persists visits across repository re-instantiation (restart)', () async {
      final prefs = await SharedPreferences.getInstance();
      final firstRepo = SharedPreferencesVisitRepository(prefs);

      final visit = Visit.createNew(
        id: 'visit-restart',
        shopName: 'Sunrise Mart',
        outcome: VisitOutcome.followUpNeeded,
        createdAt: DateTime.utc(2026, 12, 18, 9, 0),
      );
      await firstRepo.saveNew(visit);

      // Re-obtain SharedPreferences and instantiate a fresh repository instance.
      final restartedPrefs = await SharedPreferences.getInstance();
      final restartedRepo = SharedPreferencesVisitRepository(restartedPrefs);
      final loaded = await restartedRepo.getAll();

      expect(loaded, equals(<Visit>[visit]));
    });

    test(
      'updates visit metadata without duplicating and serializes concurrent writes',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final repo = SharedPreferencesVisitRepository(prefs);

        final v1 = Visit.createNew(
          id: 'v1',
          shopName: 'Alpha Store',
          outcome: VisitOutcome.notInterested,
          createdAt: DateTime.utc(2026, 12, 18, 10, 0),
        );
        final v2 = Visit.createNew(
          id: 'v2',
          shopName: 'Beta Store',
          outcome: VisitOutcome.shopClosed,
          createdAt: DateTime.utc(2026, 12, 18, 10, 5),
        );

        await Future.wait(<Future<void>>[
          repo.saveNew(v1),
          repo.saveNew(v2),
        ]);

        final retryAt = DateTime.utc(2026, 12, 18, 10, 5, 4);
        await repo.update(
          v1.copyWith(
            syncStatus: SyncStatus.failed,
            attempts: 1,
            lastError: 'Network timeout',
            nextRetryAt: retryAt,
          ),
        );

        final loaded = await repo.getAll();
        expect(loaded, hasLength(2));
        final updatedV1 = loaded.firstWhere((v) => v.id == 'v1');
        expect(updatedV1.syncStatus, SyncStatus.failed);
        expect(updatedV1.attempts, 1);
        expect(updatedV1.lastError, 'Network timeout');
        expect(updatedV1.nextRetryAt, retryAt);
      },
    );

    test(
      'resetStuckSyncing resets only syncing visits back to pending',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final repo = SharedPreferencesVisitRepository(prefs);

        final stuck = Visit.createNew(
          id: 'stuck',
          shopName: 'Stuck Shop',
          outcome: VisitOutcome.saleMade,
          createdAt: DateTime.utc(2026, 12, 18, 7, 0),
        ).copyWith(syncStatus: SyncStatus.syncing);

        final synced = Visit.createNew(
          id: 'synced',
          shopName: 'Synced Shop',
          outcome: VisitOutcome.saleMade,
          createdAt: DateTime.utc(2026, 12, 18, 7, 5),
        ).copyWith(syncStatus: SyncStatus.synced);

        final failed = Visit.createNew(
          id: 'failed',
          shopName: 'Failed Shop',
          outcome: VisitOutcome.shopClosed,
          createdAt: DateTime.utc(2026, 12, 18, 7, 10),
        ).copyWith(syncStatus: SyncStatus.failed, attempts: 2);

        await repo.saveNew(stuck);
        await repo.saveNew(synced);
        await repo.saveNew(failed);

        final count = await repo.resetStuckSyncing();
        final loaded = await repo.getAll();

        expect(count, 1);
        expect(
          loaded.firstWhere((v) => v.id == 'stuck').syncStatus,
          SyncStatus.pending,
        );
        expect(
          loaded.firstWhere((v) => v.id == 'synced').syncStatus,
          SyncStatus.synced,
        );
        expect(
          loaded.firstWhere((v) => v.id == 'failed').syncStatus,
          SyncStatus.failed,
        );
      },
    );

    test(
      'handles corrupt stored JSON without crashing or silently overwriting it',
      () async {
        const corruptRaw = '{not valid json';
        SharedPreferences.setMockInitialValues(<String, Object>{
          SharedPreferencesVisitRepository.storageKey: corruptRaw,
        });
        final prefs = await SharedPreferences.getInstance();
        String? reportedMessage;
        final repo = SharedPreferencesVisitRepository(
          prefs,
          onCorruption: (message, _) => reportedMessage = message,
        );

        // Reading does not crash and does not overwrite the corrupt key.
        final loaded = await repo.getAll();
        expect(loaded, isEmpty);
        expect(reportedMessage, isNotNull);
        expect(repo.lastCorruptionError, isNotNull);
        expect(
          prefs.getString(SharedPreferencesVisitRepository.storageKey),
          corruptRaw,
        );

        // Writing a new visit preserves the corrupt raw string in a backup key.
        final newVisit = Visit.createNew(
          id: 'fresh-1',
          shopName: 'Fresh Shop',
          outcome: VisitOutcome.saleMade,
        );
        await repo.saveNew(newVisit);

        expect(
          prefs.getString(SharedPreferencesVisitRepository.corruptBackupKey),
          corruptRaw,
        );
        expect(await repo.getAll(), equals(<Visit>[newVisit]));
      },
    );

    test(
      'handles partially corrupt JSON array by keeping valid visits and backing up raw',
      () async {
        final validJson = Visit.createNew(
          id: 'valid-1',
          shopName: 'Valid Shop',
          outcome: VisitOutcome.saleMade,
          createdAt: DateTime.utc(2026, 12, 18, 8, 0),
        ).toJson();
        final partialCorruptRaw = jsonEncode(<dynamic>[
          validJson,
          <String, dynamic>{'id': '', 'shopName': 'Broken'},
        ]);

        SharedPreferences.setMockInitialValues(<String, Object>{
          SharedPreferencesVisitRepository.storageKey: partialCorruptRaw,
        });
        final prefs = await SharedPreferences.getInstance();
        final repo = SharedPreferencesVisitRepository(prefs);

        final loaded = await repo.getAll();
        expect(loaded, hasLength(1));
        expect(loaded.first.id, 'valid-1');
        expect(repo.lastCorruptionError, isNotNull);
      },
    );
  });

  group('Visit domain validation and isToday', () {
    test('rejects empty or whitespace-only shopName', () {
      expect(validateNewVisit(shopName: '', outcome: VisitOutcome.saleMade),
          isNotNull);
      expect(validateNewVisit(shopName: '   ', outcome: VisitOutcome.saleMade),
          isNotNull);
      expect(
        validateNewVisit(shopName: 'Kiran Store', outcome: VisitOutcome.saleMade),
        isNull,
      );
      expect(
        () => Visit.createNew(
          id: 'bad',
          shopName: '   ',
          outcome: VisitOutcome.shopClosed,
        ),
        throwsArgumentError,
      );
    });

    test('isToday checks local calendar day boundaries', () {
      final nowLocal = DateTime(2026, 12, 18, 14, 0);
      final startOfDayLocal = DateTime(2026, 12, 18, 0, 0, 1);
      final endOfDayLocal = DateTime(2026, 12, 18, 23, 59, 59);
      final yesterdayLocal = DateTime(2026, 12, 17, 23, 59, 59);
      final tomorrowLocal = DateTime(2026, 12, 19, 0, 0, 0);

      Visit makeAt(DateTime localTime) => Visit.createNew(
        id: 'id-${localTime.toIso8601String()}',
        shopName: 'Day Check Shop',
        outcome: VisitOutcome.saleMade,
        createdAt: localTime.toUtc(),
      );

      expect(makeAt(startOfDayLocal).isToday(nowLocal), isTrue);
      expect(makeAt(endOfDayLocal).isToday(nowLocal), isTrue);
      expect(makeAt(yesterdayLocal).isToday(nowLocal), isFalse);
      expect(makeAt(tomorrowLocal).isToday(nowLocal), isFalse);
    });
  });
}
