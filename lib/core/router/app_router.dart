import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../constants/app_colors.dart';

/// Application router (to be wired to ChartScreen & AuthScreen in CP-1B/CP-2A).
final GoRouter appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => const _XparksFoundationShell(),
    ),
  ],
);

class _XparksFoundationShell extends StatelessWidget {
  const _XparksFoundationShell();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Xparks'),
        actions: [
          IconButton(
            tooltip: 'About & Licenses',
            icon: const Icon(Icons.info_outline),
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
      body: Center(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider),
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.candlestick_chart, size: 48, color: AppColors.bullish),
              SizedBox(height: 12),
              Text(
                'Xparks Foundation Ready (CP-0)',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: 6),
              Text(
                'FVM 3.41.9 • Riverpod 3 • swm_chart 0.20.0',
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
