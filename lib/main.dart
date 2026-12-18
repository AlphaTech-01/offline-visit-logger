import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/visit_repository.dart';
import 'state/visit_controller.dart';
import 'sync/fake_api.dart';
import 'sync/sync_engine.dart';
import 'ui/today_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final repository = SharedPreferencesVisitRepository(prefs);
  final fakeApi = FakeApi();
  final syncEngine = SyncEngine(
    repository: repository,
    transport: fakeApi,
  );
  final controller = VisitController(
    repository: repository,
    syncEngine: syncEngine,
    onSimulateOfflineChanged: (offline) => fakeApi.forceOffline = offline,
  );

  await controller.initialize();
  runApp(OfflineVisitLoggerApp(controller: controller));
}

/// Root Material 3 application shell.
class OfflineVisitLoggerApp extends StatelessWidget {
  const OfflineVisitLoggerApp({required this.controller, super.key});

  final VisitController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Offline Visit Logger',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
      ),
      home: TodayScreen(controller: controller),
    );
  }
}
