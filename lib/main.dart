import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'core/bootstrap/app_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppBootstrap.initialize();
  runApp(
    ProviderScope(
      // Riverpod 3 retries failed providers automatically; disable globally so
      // retries & 429 failover live strictly in the data layer.
      retry: (_, _) => null,
      child: const XparksApp(),
    ),
  );
}
