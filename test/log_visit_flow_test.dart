import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offline_visit_logger/data/visit_repository.dart';
import 'package:offline_visit_logger/main.dart';
import 'package:offline_visit_logger/state/visit_controller.dart';
import 'package:offline_visit_logger/sync/fake_api.dart';
import 'package:offline_visit_logger/sync/sync_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('logging a visit offline shows it on TodayScreen as Pending', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final repo = SharedPreferencesVisitRepository(prefs);
    final api = FakeApi(
      minLatency: Duration.zero,
      maxLatency: Duration.zero,
      forceOffline: true,
    );
    final fixedNow = DateTime(2026, 12, 18, 11, 30);
    final engine = SyncEngine(
      repository: repo,
      transport: api,
      clock: () => fixedNow,
    );
    final controller = VisitController(
      repository: repo,
      syncEngine: engine,
      onSimulateOfflineChanged: (offline) => api.forceOffline = offline,
      clock: () => fixedNow,
      checkConnected: () async => false,
      connectivityChanges: const Stream<bool>.empty(),
    );
    addTearDown(controller.dispose);

    await controller.initialize();

    await tester.pumpWidget(OfflineVisitLoggerApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('No visits logged today'), findsOneWidget);

    await tester.tap(find.byKey(const Key('logVisitFab')));
    await tester.pumpAndSettle();

    // Submit starts disabled while shop name is blank.
    final submitButton = tester.widget<FilledButton>(
      find.byKey(const Key('submitVisitButton')),
    );
    expect(submitButton.onPressed, isNull);

    await tester.enterText(
      find.byKey(const Key('shopNameField')),
      'Lakshmi General Store',
    );
    await tester.pump();

    await tester.enterText(
      find.byKey(const Key('noteField')),
      'Restock order next week',
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('submitVisitButton')));
    await tester.pumpAndSettle();

    expect(find.text("Today's Visits"), findsOneWidget);
    expect(find.text('Lakshmi General Store'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('1 unsynced visit saved on device'), findsOneWidget);
  });
}
