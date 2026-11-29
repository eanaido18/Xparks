import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:xparks/features/alerts/domain/entities/price_alert.dart';
import 'package:xparks/features/alerts/presentation/providers/alert_providers.dart';

/// Keeps the alert monitor running and shows an in-app banner + system sound
/// for every triggered alert. Mount once above the app shell (CP-3).
class AlertBannerHost extends ConsumerWidget {
  const AlertBannerHost({super.key, required this.child});

  final Widget child;

  static String describe(PriceAlert a) {
    final price = NumberFormat.decimalPattern().format(a.targetPrice);
    final what = switch (a.condition) {
      AlertCondition.crossingUp => 'crossed above $price',
      AlertCondition.crossingDown => 'crossed below $price',
      AlertCondition.gte => 'is at or above $price',
      AlertCondition.lte => 'is at or below $price',
    };
    return '${a.symbol} $what${a.note.isEmpty ? '' : ' — ${a.note}'}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(alertMonitorProvider, (previous, next) {
      final shown = {for (final a in previous ?? const <PriceAlert>[]) a.id};
      final messenger = ScaffoldMessenger.maybeOf(context);
      for (final alert in next.where((a) => !shown.contains(a.id))) {
        SystemSound.play(SystemSoundType.alert);
        messenger?.showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.notifications_active, color: Colors.amber),
                const SizedBox(width: 8),
                Expanded(child: Text(describe(alert))),
              ],
            ),
            duration: const Duration(seconds: 8),
            action: SnackBarAction(label: 'Dismiss', onPressed: () {}),
          ),
        );
        ref.read(alertMonitorProvider.notifier).acknowledge(alert.id);
      }
    });
    return child;
  }
}
