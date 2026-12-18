import 'package:flutter/material.dart';

import '../../domain/visit.dart';

/// Displays a status pill for a visit's current [SyncStatus].
class SyncBadge extends StatelessWidget {
  const SyncBadge({required this.status, super.key});

  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final (
      String label,
      IconData icon,
      Color backgroundColor,
      Color foregroundColor,
    ) = switch (status) {
      SyncStatus.pending => (
        'Pending',
        Icons.schedule,
        const Color(0xFFFFF3CD),
        const Color(0xFF7A4F01),
      ),
      SyncStatus.syncing => (
        'Syncing',
        Icons.sync,
        const Color(0xFFDCEEFF),
        const Color(0xFF0A4E8A),
      ),
      SyncStatus.synced => (
        'Synced',
        Icons.check_circle_outline,
        const Color(0xFFDDF5E5),
        const Color(0xFF145A32),
      ),
      SyncStatus.failed => (
        'Failed - will retry',
        Icons.error_outline,
        const Color(0xFFFCE4E4),
        const Color(0xFF8E1B1B),
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: foregroundColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: foregroundColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
