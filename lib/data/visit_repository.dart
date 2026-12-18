import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/visit.dart';

/// Persistence boundary for locally stored shop visits.
abstract class VisitRepository {
  /// Returns all stored visits in persistence order.
  Future<List<Visit>> getAll();

  /// Persists a newly created visit locally.
  Future<void> saveNew(Visit visit);

  /// Updates an existing visit matched by [Visit.id].
  Future<void> update(Visit visit);

  /// Resets any visits left in [SyncStatus.syncing] back to [SyncStatus.pending]
  /// (e.g. after an unexpected app termination) and returns the count reset.
  Future<int> resetStuckSyncing();
}

/// [VisitRepository] backed by `SharedPreferences` using a single versioned JSON
/// list and a serialized write queue to prevent concurrent read-modify-write races.
class SharedPreferencesVisitRepository implements VisitRepository {
  SharedPreferencesVisitRepository(
    this._prefs, {
    void Function(String message, Object error)? onCorruption,
  }) : _onCorruption = onCorruption;

  static const String storageKey = 'offline_visit_logger.visits.v1';
  static const String corruptBackupKey =
      'offline_visit_logger.visits.v1.corrupt_backup';

  final SharedPreferences _prefs;
  final void Function(String message, Object error)? _onCorruption;

  Future<void> _queue = Future<void>.value();
  String? _lastCorruptionError;

  /// Non-null if corrupt stored JSON was encountered during a read.
  String? get lastCorruptionError => _lastCorruptionError;

  @override
  Future<List<Visit>> getAll() {
    return _enqueue(() async {
      final result = _readState();
      return List<Visit>.unmodifiable(result.visits);
    });
  }

  @override
  Future<void> saveNew(Visit visit) {
    return _enqueue(() async {
      final state = _readState();
      final updated = List<Visit>.of(state.visits);
      final existingIndex = updated.indexWhere((item) => item.id == visit.id);
      if (existingIndex >= 0) {
        updated[existingIndex] = visit;
      } else {
        updated.add(visit);
      }
      await _writeVisits(updated, state);
    });
  }

  @override
  Future<void> update(Visit visit) {
    return _enqueue(() async {
      final state = _readState();
      final updated = List<Visit>.of(state.visits);
      final index = updated.indexWhere((item) => item.id == visit.id);
      if (index < 0) {
        throw StateError('Cannot update unknown visit id: ${visit.id}');
      }
      updated[index] = visit;
      await _writeVisits(updated, state);
    });
  }

  @override
  Future<int> resetStuckSyncing() {
    return _enqueue(() async {
      final state = _readState();
      var resetCount = 0;
      final updated = state.visits.map((visit) {
        if (visit.syncStatus == SyncStatus.syncing) {
          resetCount += 1;
          return visit.copyWith(syncStatus: SyncStatus.pending);
        }
        return visit;
      }).toList();

      if (resetCount > 0) {
        await _writeVisits(updated, state);
      }
      return resetCount;
    });
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  _ReadState _readState() {
    final raw = _prefs.getString(storageKey);
    if (raw == null || raw.trim().isEmpty) {
      return const _ReadState(visits: <Visit>[], hadCorruptPayload: false);
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) {
        final error = const FormatException('Stored visits root is not a JSON list.');
        _recordCorruption('Stored visit data had an unexpected format.', error);
        return _ReadState(
          visits: const <Visit>[],
          hadCorruptPayload: true,
          rawCorruptPayload: raw,
        );
      }

      final visits = <Visit>[];
      var skippedCorruptEntry = false;
      Object? firstEntryError;

      for (final entry in decoded) {
        try {
          if (entry is! Map<String, dynamic>) {
            throw const FormatException('Visit entry is not a JSON object.');
          }
          visits.add(Visit.fromJson(entry));
        } catch (error) {
          skippedCorruptEntry = true;
          firstEntryError ??= error;
        }
      }

      if (skippedCorruptEntry) {
        _recordCorruption(
          'Skipped one or more corrupt visit entries while loading.',
          firstEntryError!,
        );
      }

      return _ReadState(
        visits: visits,
        hadCorruptPayload: skippedCorruptEntry,
        rawCorruptPayload: skippedCorruptEntry ? raw : null,
      );
    } catch (error) {
      _recordCorruption('Stored visit JSON could not be parsed.', error);
      return _ReadState(
        visits: const <Visit>[],
        hadCorruptPayload: true,
        rawCorruptPayload: raw,
      );
    }
  }

  Future<void> _writeVisits(List<Visit> visits, _ReadState priorState) async {
    // Preserve any corrupt payload in a backup key before rewriting storageKey
    // so corrupted data is never silently discarded.
    if (priorState.hadCorruptPayload && priorState.rawCorruptPayload != null) {
      await _prefs.setString(corruptBackupKey, priorState.rawCorruptPayload!);
    }

    final encoded = jsonEncode(visits.map((v) => v.toJson()).toList());
    await _prefs.setString(storageKey, encoded);
  }

  void _recordCorruption(String message, Object error) {
    _lastCorruptionError = '$message ($error)';
    _onCorruption?.call(message, error);
  }
}

class _ReadState {
  const _ReadState({
    required this.visits,
    required this.hadCorruptPayload,
    this.rawCorruptPayload,
  });

  final List<Visit> visits;
  final bool hadCorruptPayload;
  final String? rawCorruptPayload;
}
