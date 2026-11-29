import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;
import 'package:xparks/core/bootstrap/app_bootstrap.dart';
import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/alerts/data/alert_monitor_engine.dart';
import 'package:xparks/features/alerts/data/datasources/alert_local_data_source.dart';
import 'package:xparks/features/alerts/data/datasources/alert_remote_data_source.dart';
import 'package:xparks/features/alerts/data/dto/alert_dto.dart';
import 'package:xparks/features/alerts/data/repositories/alert_repositories.dart';
import 'package:xparks/features/alerts/domain/entities/price_alert.dart';
import 'package:xparks/features/alerts/domain/repositories/alert_repository.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/market_data/domain/entities/live_price_request.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/presentation/providers/live_price_providers.dart';

const String kAlertsPriceConsumerId = 'alerts';

final alertRepositoryProvider = Provider<AlertRepository>((ref) {
  if (ref.watch(isGuestProvider) || !AppBootstrap.isSupabaseReady) {
    return GuestAlertRepository(
      AlertLocalDataSource(Hive.box<String>(HiveBoxes.guestAlerts)),
    );
  }
  return CloudAlertRepository(
    remote: SupabaseAlertRemoteDataSource(Supabase.instance.client),
    cache: AlertLocalDataSource(Hive.box<String>(HiveBoxes.userAlerts)),
  );
});

final alertsControllerProvider =
    AsyncNotifierProvider<AlertsController, List<PriceAlert>>(AlertsController.new);

/// All alerts (active first in the UI). Mutations rethrow [Failure]s.
class AlertsController extends AsyncNotifier<List<PriceAlert>> {
  @override
  Future<List<PriceAlert>> build() => ref.watch(alertRepositoryProvider).getAlerts();

  List<PriceAlert> get _current => state.value ?? const [];

  Future<PriceAlert> create(PriceAlert draft) async {
    if (activeCount(_current) >= QuotaLimits.maxActiveAlertsFreeTier) throw alertQuotaFailure;
    final created = await ref.read(alertRepositoryProvider).createAlert(draft);
    state = AsyncData([created, ..._current]);
    return created;
  }

  Future<void> delete(String alertId) async {
    await ref.read(alertRepositoryProvider).deleteAlert(alertId);
    state = AsyncData(_current.where((a) => a.id != alertId).toList());
  }

  /// Local state update after the monitor marked an alert triggered.
  void markLocallyTriggered(String alertId) {
    state = AsyncData([
      for (final a in _current)
        a.id == alertId && a.isActive ? AlertDto.triggered(a, DateTime.now().toUtc()) : a,
    ]);
  }
}

/// Evaluates active alerts against `livePricesProvider` while the app is
/// open. State = triggered alerts not yet shown by [AlertBannerHost].
final alertMonitorProvider =
    NotifierProvider<AlertMonitor, List<PriceAlert>>(AlertMonitor.new);

class AlertMonitor extends Notifier<List<PriceAlert>> {
  final AlertMonitorEngine _engine = AlertMonitorEngine();
  final List<PriceAlert> _pending = [];

  @override
  List<PriceAlert> build() {
    final alerts = ref.watch(alertsControllerProvider).value ?? const <PriceAlert>[];
    final active = alerts.where((a) => a.isActive).toList();
    if (active.isNotEmpty) {
      final symbols = {
        for (final a in active)
          MarketSymbol(symbol: a.symbol, displayName: a.symbol, assetClass: a.assetClass, exchange: ''),
      };
      ref.listen(
        livePricesProvider(LivePriceRequest(kAlertsPriceConsumerId, symbols)),
        (_, next) {
          final prices = next.value;
          if (prices == null) return;
          for (final alert in _engine.evaluate(active, prices)) {
            unawaited(_fire(alert));
          }
        },
        fireImmediately: true,
      );
    }
    return List.of(_pending);
  }

  /// Shows a banner only for the first tab/device that flips the alert
  /// (`mark_alert_triggered` returns true once).
  Future<void> _fire(PriceAlert alert) async {
    try {
      final first = await ref.read(alertRepositoryProvider).markTriggered(alert.id);
      if (!ref.mounted) return;
      ref.read(alertsControllerProvider.notifier).markLocallyTriggered(alert.id);
      if (first) {
        _pending.add(alert);
        state = List.of(_pending);
      }
    } on Failure {
      _engine.forget(alert.id); // transient failure: allow a retry on the next tick
    }
  }

  void acknowledge(String alertId) {
    _pending.removeWhere((a) => a.id == alertId);
    state = List.of(_pending);
  }
}
