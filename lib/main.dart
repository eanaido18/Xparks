import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/chart/presentation/controllers/workspace_sync_controller.dart';
import 'package:xparks/features/market_data/presentation/providers/live_price_providers.dart';
import 'package:xparks/features/watchlist/presentation/providers/watchlist_providers.dart';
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
      overrides: [
        migrationWorkspaceRepositoryProvider.overrideWith(
          (ref) => ref.watch(workspaceRepositoryProvider),
        ),
        watchlistLivePricesProvider.overrideWith((ref, request) {
          final hub = ref.watch(livePriceHubProvider);
          final lease = hub.acquire(request.consumerId, request.symbols);
          ref.onDispose(lease.release);
          return hub.watchPrices();
        }),
      ],
      child: const XparksApp(),
    ),
  );
}
