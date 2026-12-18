import 'dart:math';

import '../domain/visit.dart';
import 'sync_transport.dart';

/// Error thrown by [FakeApi] when offline simulation or a random failure triggers.
class FakeApiException implements Exception {
  const FakeApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// In-memory stub endpoint simulating latency, random failures, offline mode,
/// and idempotent deduplication by [Visit.id].
class FakeApi implements SyncTransport {
  FakeApi({
    this.minLatency = const Duration(milliseconds: 150),
    this.maxLatency = const Duration(milliseconds: 450),
    this.failureRate = 0.0,
    this.forceOffline = false,
    Random? random,
  }) : assert(failureRate >= 0.0 && failureRate <= 1.0),
       assert(maxLatency >= minLatency),
       _random = random ?? Random();

  final Duration minLatency;
  final Duration maxLatency;
  double failureRate;
  bool forceOffline;
  final Random _random;

  final Set<String> _receivedIds = <String>{};

  /// Unmodifiable view of unique visit IDs accepted during this session.
  Set<String> get receivedIds => Set<String>.unmodifiable(_receivedIds);

  @override
  Future<void> send(Visit visit) async {
    final minMs = minLatency.inMilliseconds;
    final maxMs = maxLatency.inMilliseconds;
    if (maxMs > 0) {
      final span = maxMs - minMs;
      final delayMs = span > 0 ? minMs + _random.nextInt(span + 1) : minMs;
      if (delayMs > 0) {
        await Future<void>.delayed(Duration(milliseconds: delayMs));
      }
    }

    if (forceOffline) {
      throw const FakeApiException('Offline mode is enabled.');
    }

    if (failureRate > 0.0 && _random.nextDouble() < failureRate) {
      throw const FakeApiException('Simulated server error (503).');
    }

    // Idempotent insert: adding an already-seen visit id is a safe no-op.
    _receivedIds.add(visit.id);
  }
}
