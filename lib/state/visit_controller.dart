import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/visit_repository.dart';
import '../domain/visit.dart';
import '../sync/sync_engine.dart';

/// Coordinates visit persistence, today's filtered view, connectivity triggers,
/// and retry scheduling for the UI.
class VisitController extends ChangeNotifier {
  VisitController({
    required this._repository,
    required this._syncEngine,
    this._onSimulateOfflineChanged,
    Clock? clock,
    String Function()? idGenerator,
    Future<bool> Function()? checkConnected,
    Stream<bool>? connectivityChanges,
  }) : _clock = clock ?? DateTime.now,
       _idGenerator = idGenerator ?? (() => const Uuid().v4()),
       _checkConnected = checkConnected ?? _defaultCheckConnected,
       _connectivityChanges =
           connectivityChanges ?? _defaultConnectivityStream();

  final VisitRepository _repository;
  final SyncEngine _syncEngine;
  final void Function(bool offline)? _onSimulateOfflineChanged;
  final Clock _clock;
  final String Function() _idGenerator;
  final Future<bool> Function() _checkConnected;
  final Stream<bool> _connectivityChanges;

  List<Visit> _allVisits = const <Visit>[];
  bool _isLoading = false;
  bool _isSyncing = false;
  bool _simulateOffline = false;
  bool _isNetworkConnected = true;
  bool _disposed = false;

  Timer? _retryTimer;
  StreamSubscription<bool>? _connectivitySubscription;

  /// Visits logged during the device's current local calendar day, newest first.
  List<Visit> get todaysVisits {
    final now = _clock();
    final filtered = _allVisits.where((visit) => visit.isToday(now)).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return List<Visit>.unmodifiable(filtered);
  }

  /// Total number of unsynced visits across all dates.
  int get unsyncedCount =>
      _allVisits.where((v) => v.syncStatus != SyncStatus.synced).length;

  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;
  bool get simulateOffline => _simulateOffline;
  bool get isNetworkConnected => _isNetworkConnected;
  bool get isEffectivelyOnline => _isNetworkConnected && !_simulateOffline;

  static Future<bool> _defaultCheckConnected() async {
    try {
      final results = await Connectivity().checkConnectivity();
      return results.any((result) => result != ConnectivityResult.none);
    } catch (_) {
      return true;
    }
  }

  static Stream<bool> _defaultConnectivityStream() {
    try {
      return Connectivity().onConnectivityChanged.map(
        (results) => results.any((result) => result != ConnectivityResult.none),
      );
    } catch (_) {
      return const Stream<bool>.empty();
    }
  }

  /// Recovers any stuck `syncing` visits, loads stored visits, attaches the
  /// connectivity listener, and triggers the initial sync pass.
  Future<void> initialize() async {
    _isLoading = true;
    _safeNotify();

    await _syncEngine.recoverStuckSyncing();
    _allVisits = await _repository.getAll();
    _isNetworkConnected = await _checkConnected();

    _isLoading = false;
    _safeNotify();

    await _connectivitySubscription?.cancel();
    _connectivitySubscription = _connectivityChanges.listen((connected) {
      final wasOffline = !_isNetworkConnected;
      _isNetworkConnected = connected;
      _safeNotify();

      if (connected && wasOffline && !_simulateOffline) {
        unawaited(_runSync(ignoreBackoff: true));
      } else if (!connected) {
        _retryTimer?.cancel();
      }
    });

    if (isEffectivelyOnline) {
      await _runSync();
    } else {
      _scheduleRetryTimer();
    }
  }

  /// Saves a new visit to local storage first, updates the UI immediately,
  /// and triggers a background sync without blocking the caller.
  Future<Visit> logVisit({
    required String shopName,
    required VisitOutcome outcome,
    String note = '',
  }) async {
    final visit = Visit.createNew(
      id: _idGenerator(),
      shopName: shopName,
      outcome: outcome,
      note: note,
      createdAt: _clock(),
    );

    await _repository.saveNew(visit);
    _allVisits = await _repository.getAll();
    _safeNotify();

    if (isEffectivelyOnline) {
      unawaited(_runSync());
    }
    return visit;
  }

  /// Toggles the dev offline simulation switch. Turning it off triggers sync.
  void setSimulateOffline(bool offline) {
    if (_simulateOffline == offline) {
      return;
    }
    _simulateOffline = offline;
    _onSimulateOfflineChanged?.call(offline);
    _safeNotify();

    if (isEffectivelyOnline) {
      unawaited(_runSync(ignoreBackoff: true));
    } else {
      _retryTimer?.cancel();
    }
  }

  /// Manually triggers an immediate sync, ignoring retry backoff delays.
  Future<void> syncNow() {
    return _runSync(ignoreBackoff: true);
  }

  Future<void> _runSync({bool ignoreBackoff = false}) async {
    if (_disposed || _syncEngine.isSyncing) {
      return;
    }

    _isSyncing = true;
    _safeNotify();

    try {
      await _syncEngine.sync(ignoreBackoff: ignoreBackoff);
      if (_disposed) {
        return;
      }
      _allVisits = await _repository.getAll();
    } finally {
      _isSyncing = false;
      _safeNotify();
      _scheduleRetryTimer();
    }
  }

  void _scheduleRetryTimer() {
    _retryTimer?.cancel();
    if (_disposed || !isEffectivelyOnline) {
      return;
    }

    DateTime? earliestRetry;
    for (final visit in _allVisits) {
      if (visit.syncStatus == SyncStatus.failed && visit.nextRetryAt != null) {
        if (earliestRetry == null ||
            visit.nextRetryAt!.isBefore(earliestRetry)) {
          earliestRetry = visit.nextRetryAt;
        }
      }
    }

    if (earliestRetry == null) {
      return;
    }

    final now = _clock().toUtc();
    final diff = earliestRetry.difference(now);
    final delay = diff.isNegative ? Duration.zero : diff;

    _retryTimer = Timer(delay, () {
      if (!_disposed && isEffectivelyOnline) {
        unawaited(_runSync());
      }
    });
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    unawaited(_connectivitySubscription?.cancel());
    super.dispose();
  }
}
