import 'package:flutter/material.dart';

import '../state/visit_controller.dart';
import 'log_visit_screen.dart';
import 'widgets/visit_tile.dart';

/// Home screen showing today's logged visits, unsynced count banner,
/// offline simulation switch, and manual Sync now trigger.
class TodayScreen extends StatelessWidget {
  const TodayScreen({required this.controller, super.key});

  final VisitController controller;

  Future<void> _openLogVisit(BuildContext context) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => LogVisitScreen(controller: controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final visits = controller.todaysVisits;
        final unsyncedCount = controller.unsyncedCount;

        return Scaffold(
          appBar: AppBar(
            title: const Text("Today's Visits"),
            actions: <Widget>[
              TextButton.icon(
                key: const Key('syncNowButton'),
                onPressed: controller.isSyncing ? null : controller.syncNow,
                icon: controller.isSyncing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync),
                label: Text(controller.isSyncing ? 'Syncing' : 'Sync now'),
              ),
            ],
          ),
          body: Column(
            children: <Widget>[
              Material(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: SwitchListTile(
                  key: const Key('simulateOfflineSwitch'),
                  dense: true,
                  title: const Text('Simulate offline'),
                  subtitle: Text(
                    controller.isEffectivelyOnline
                        ? 'Online — automatic sync active'
                        : 'Offline — visits saved safely on device',
                  ),
                  value: controller.simulateOffline,
                  onChanged: controller.setSimulateOffline,
                ),
              ),
              if (unsyncedCount > 0)
                Container(
                  key: const Key('unsyncedBanner'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  color: const Color(0xFFFFF3CD),
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.cloud_off,
                        size: 18,
                        color: Color(0xFF7A4F01),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '$unsyncedCount unsynced '
                          '${unsyncedCount == 1 ? 'visit' : 'visits'} '
                          'saved on device',
                          style: const TextStyle(
                            color: Color(0xFF7A4F01),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: controller.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : visits.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Icons.storefront_outlined,
                                size: 48,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'No visits logged today',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Tap Log Visit below. Visits save locally first even without signal.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: controller.syncNow,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                          itemCount: visits.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, index) =>
                              VisitTile(visit: visits[index]),
                        ),
                      ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('logVisitFab'),
            onPressed: () => _openLogVisit(context),
            icon: const Icon(Icons.add),
            label: const Text('Log Visit'),
          ),
        );
      },
    );
  }
}
