import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app.dart';
import 'core/di/app_environment.dart';
import 'core/di/providers.dart';
import 'core/errors/error_handler.dart';
import 'core/lifecycle/lifecycle_coordinator.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GlobalErrorHandler.instance.install();
  LifecycleCoordinator.instance.install();

  // PDFium (motor de pdfrx) debe estar listo antes de generar portadas.
  await pdfrxFlutterInitialize();

  // Windows: sqfliteFfiInit() + databaseFactoryFfi; Android: plugin nativo.
  final AppEnvironment env = await AppEnvironment.bootstrap();

  runApp(
    ProviderScope(
      overrides: <Override>[appEnvironmentProvider.overrideWithValue(env)],
      child: const AetherLibraApp(),
    ),
  );
}
