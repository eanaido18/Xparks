import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:xparks/core/constants/app_colors.dart';
import 'package:xparks/features/alerts/presentation/widgets/alert_banner_host.dart';
import 'package:xparks/features/alerts/presentation/widgets/alerts_panel.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/auth/presentation/screens/auth_screen.dart';
import 'package:xparks/features/auth/presentation/widgets/guest_migration_listener.dart';
import 'package:xparks/features/chart/presentation/controllers/active_symbol_controller.dart';
import 'package:xparks/features/chart/presentation/screens/chart_screen.dart';
import 'package:xparks/features/chart/presentation/widgets/drawing_tool_provider.dart';
import 'package:xparks/features/chart/presentation/widgets/drawing_toolbar.dart';
import 'package:xparks/features/paper_trading/presentation/widgets/paper_trading_panel.dart';
import 'package:xparks/features/watchlist/presentation/widgets/watchlist_panel.dart';

GoRouter createAppRouter({String initialLocation = '/'}) => GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const _XparksHomeShell(),
        ),
        GoRoute(
          path: '/auth',
          builder: (context, state) => AuthScreen(
            onDone: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/');
              }
            },
          ),
        ),
      ],
    );

/// Shared application router wired at CP-3 to ChartScreen + AuthScreen.
final GoRouter appRouter = createAppRouter();

class _XparksHomeShell extends ConsumerWidget {
  const _XparksHomeShell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeTool = ref.watch(activeDrawingToolProvider);

    return GuestMigrationListener(
      child: AlertBannerHost(
        child: ChartScreen(
          activeTool: activeTool,
          onDrawingCreated: () =>
              ref.read(activeDrawingToolProvider.notifier).completeDrawing(),
          leftToolbar: const DrawingToolbar(),
          rightWatchlistPanel: WatchlistPanel(
            onSymbolSelected: (item) =>
                ref.read(activeSymbolProvider.notifier).select(item.symbol),
          ),
          alertsPanel: const AlertsPanel(),
          bottomTradePanel: const PaperTradingPanel(),
          headerActions: [
            const _AccountHeaderAction(),
            IconButton(
              tooltip: 'About & Licenses',
              icon: const Icon(Icons.info_outline, size: 18),
              onPressed: () {
                showAboutDialog(
                  context: context,
                  applicationName: 'Xparks',
                  applicationVersion: '0.1.0+1',
                  applicationLegalese:
                      'Chart rendering powered by swm_chart (port of TradingView Lightweight Charts™ under Apache-2.0 License).',
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountHeaderAction extends ConsumerWidget {
  const _AccountHeaderAction();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGuest = ref.watch(isGuestProvider);
    final user = ref.watch(authStateProvider).value;

    if (isGuest) {
      return TextButton.icon(
        key: const Key('header-signin'),
        onPressed: () => context.push('/auth'),
        icon: const Icon(Icons.login, size: 16),
        label: const Text('Sign In'),
        style: TextButton.styleFrom(
          foregroundColor: AppColors.accent,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );
    }

    final label = (user?.displayName?.trim().isNotEmpty ?? false)
        ? user!.displayName!
        : (user?.email ?? 'Account');

    return PopupMenuButton<String>(
      key: const Key('header-account-menu'),
      tooltip: label,
      icon: const Icon(Icons.account_circle, color: AppColors.bullish, size: 20),
      onSelected: (value) async {
        if (value == 'signout') {
          await ref.read(authControllerProvider.notifier).signOut();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          enabled: false,
          child: Text(
            label,
            style: const TextStyle(color: AppColors.textPrimary),
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'signout',
          child: Text('Sign Out'),
        ),
      ],
    );
  }
}
