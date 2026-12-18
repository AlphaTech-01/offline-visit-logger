import 'dart:math';

import '../data/visit_repository.dart';
import '../domain/visit.dart';
import 'sync_transport.dart';

/// Clock source returning the current time (injected for deterministic tests).
typedef Clock = DateTime Function();

/// Configuration for exponential backoff with additive jitter.
class BackoffConfig {
  const BackoffConfig({
    this.baseDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(seconds: 60),
    this.jitterRatio = 0.2,
  }) : assert(jitterRatio >= 0.0);

  final Duration baseDelay;
  final Duration maxDelay;
  final double jitterRatio;
}

/// Summary of a single [SyncEngine.sync] execution.
class SyncRunResult {
  const SyncRunResult({
    required this.attempted,
    required this.succeeded,
    required this.failed,
    required this.skippedDueToLock,
  });

  final int attempted;
  final int succeeded;
  final int failed;
  final bool skippedDueToLock;
}

/// Coordinates local-first visit synchronization, backoff retries, crash
/// recovery, and single-flight concurrency locking.
class SyncEngine {
  SyncEngine({
    required this._repository,
    required this._transport,
    Clock? clock,
    Random? random,
    this._backoffConfig = const BackoffConfig(),
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random();

  final VisitRepository _repository;
  final SyncTransport _transport;
  final Clock _clock;
  final Random _random;
  final BackoffConfig _backoffConfig;

  bool _isSyncing = false;

  /// Whether a sync pass is currently running.
  bool get isSyncing => _isSyncing;

  /// Resets any visits left in [SyncStatus.syncing] after an unexpected shutdown.
  Future<int> recoverStuckSyncing() {
    return _repository.resetStuckSyncing();
  }

  /// Computes `min(maxDelay, baseDelay * 2^(attempts - 1)) + jitter`.
  Duration computeBackoff(int attempts) {
    if (attempts <= 0) {
      return Duration.zero;
    }

    final baseMs = _backoffConfig.baseDelay.inMilliseconds;
    final maxMs = _backoffConfig.maxDelay.inMilliseconds;
    final cappedExponent = min(attempts - 1, 20);
    final exponentialMs = baseMs * (1 << cappedExponent);
    final clampedMs = min(maxMs, exponentialMs);

    final maxJitterMs = (clampedMs * _backoffConfig.jitterRatio).round();
    final jitterMs = maxJitterMs > 0 ? _random.nextInt(maxJitterMs + 1) : 0;

    return Duration(milliseconds: clampedMs + jitterMs);
  }

  /// Uploads all eligible unsynced visits (across all dates).
  ///
  /// When [ignoreBackoff] is `false`, `failed` visits are skipped until their
  /// `nextRetryAt` timestamp has arrived. Concurrent calls return immediately
  /// with `skippedDueToLock: true`.
  Future<SyncRunResult> sync({bool ignoreBackoff = false}) async {
    if (_isSyncing) {
      return const SyncRunResult(
        attempted: 0,
        succeeded: 0,
        failed: 0,
        skippedDueToLock: true,
      );
    }

    _isSyncing = true;
    try {
      final visits = await _repository.getAll();
      final now = _clock().toUtc();

      final dueVisits = visits.where((visit) {
        if (visit.syncStatus == SyncStatus.pending) {
          return true;
        }
        if (visit.syncStatus == SyncStatus.failed) {
          if (ignoreBackoff || visit.nextRetryAt == null) {
            return true;
          }
          return !now.isBefore(visit.nextRetryAt!);
        }
        return false;
      }).toList();

      var succeeded = 0;
      var failed = 0;

      for (final visit in dueVisits) {
        final syncingVisit = visit.copyWith(syncStatus: SyncStatus.syncing);
        await _repository.update(syncingVisit);

        try {
          await _transport.send(syncingVisit);
          final syncedVisit = syncingVisit.copyWith(
            syncStatus: SyncStatus.synced,
            clearLastError: true,
            clearNextRetryAt: true,
          );
          await _repository.update(syncedVisit);
          succeeded += 1;
        } catch (error) {
          final attemptTime = _clock().toUtc();
          final nextAttempts = syncingVisit.attempts + 1;
          final delay = computeBackoff(nextAttempts);
          final failedVisit = syncingVisit.copyWith(
            syncStatus: SyncStatus.failed,
            attempts: nextAttempts,
            lastError: error.toString(),
            nextRetryAt: attemptTime.add(delay),
          );
          await _repository.update(failedVisit);
          failed += 1;
        }
      }

      return SyncRunResult(
        attempted: dueVisits.length,
        succeeded: succeeded,
        failed: failed,
        skippedDueToLock: false,
      );
    } finally {
      _isSyncing = false;
    }
  }
}
