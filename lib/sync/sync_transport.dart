import '../domain/visit.dart';

/// Transport boundary for uploading a locally saved [Visit] to a remote endpoint.
abstract class SyncTransport {
  /// Sends [visit] to the remote endpoint.
  ///
  /// Implementations must be idempotent on [Visit.id] and throw on failure.
  Future<void> send(Visit visit);
}
