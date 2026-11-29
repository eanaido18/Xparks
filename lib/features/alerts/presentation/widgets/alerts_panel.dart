import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:xparks/core/constants/app_colors.dart';
import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/alerts/data/repositories/alert_repositories.dart';
import 'package:xparks/features/alerts/domain/entities/price_alert.dart';
import 'package:xparks/features/alerts/presentation/providers/alert_providers.dart';
import 'package:xparks/features/chart/presentation/controllers/active_symbol_controller.dart';
import 'package:xparks/features/market_data/domain/entities/live_price_request.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/presentation/providers/live_price_providers.dart';

const _conditionLabels = {
  AlertCondition.crossingUp: 'Crosses above',
  AlertCondition.crossingDown: 'Crosses below',
  AlertCondition.gte: 'At or above',
  AlertCondition.lte: 'At or below',
};

/// Price alerts list + create form for the active chart symbol.
class AlertsPanel extends ConsumerWidget {
  const AlertsPanel({super.key});

  Future<void> _guard(BuildContext context, Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await action();
    } on Failure catch (f) {
      messenger?.showSnackBar(SnackBar(content: Text(f.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alertsAsync = ref.watch(alertsControllerProvider);
    final alerts = alertsAsync.value ?? const <PriceAlert>[];
    final active = activeCount(alerts);
    final isFull = active >= QuotaLimits.maxActiveAlertsFreeTier;
    final sorted = [
      ...alerts.where((a) => a.isActive),
      ...alerts.where((a) => !a.isActive),
    ];

    return Material(
      color: AppColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
            child: Row(
              children: [
                const Text('Alerts', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                Text(
                  '$active/${QuotaLimits.maxActiveAlertsFreeTier} active',
                  key: const Key('alerts-count'),
                  style: TextStyle(
                    fontSize: 12,
                    color: isFull ? AppColors.bearish : AppColors.textMuted,
                  ),
                ),
                const Spacer(),
                IconButton(
                  key: const Key('alerts-add'),
                  tooltip: isFull ? 'Alert limit reached (max 20 active)' : 'New alert',
                  icon: const Icon(Icons.add_alert_outlined),
                  onPressed: isFull
                      ? null
                      : () => _guard(context, () async {
                            final draft = await showDialog<PriceAlert>(
                              context: context,
                              builder: (_) => CreateAlertDialog(symbol: ref.read(activeSymbolProvider)),
                            );
                            if (draft != null) {
                              await ref.read(alertsControllerProvider.notifier).create(draft);
                            }
                          }),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: switch (alertsAsync) {
              AsyncError(:final error) when alertsAsync.value == null => Center(
                  child: TextButton(
                    onPressed: () => ref.invalidate(alertsControllerProvider),
                    child: Text('${error is Failure ? error.message : 'Could not load alerts'} — Retry'),
                  ),
                ),
              _ when alertsAsync.value == null => const Center(child: CircularProgressIndicator()),
              _ when sorted.isEmpty => const Center(
                  child: Text('No alerts yet.', style: TextStyle(color: AppColors.textMuted)),
                ),
              _ => ListView(
                  children: [
                    for (final a in sorted)
                      ListTile(
                        key: Key('alert-${a.id}'),
                        dense: true,
                        leading: Icon(
                          a.isActive ? Icons.notifications_active_outlined : Icons.check_circle_outline,
                          size: 18,
                          color: a.isActive ? AppColors.accent : AppColors.textMuted,
                        ),
                        title: Text('${a.symbol} · ${_conditionLabels[a.condition]} '
                            '${NumberFormat.decimalPattern().format(a.targetPrice)}'),
                        subtitle: Text(
                          a.isActive
                              ? (a.note.isEmpty ? 'Active' : a.note)
                              : 'Triggered${a.triggeredAt == null ? '' : ' ${DateFormat('MMM d HH:mm').format(a.triggeredAt!.toLocal())}'}',
                          style: const TextStyle(color: AppColors.textMuted),
                        ),
                        trailing: IconButton(
                          key: Key('alert-delete-${a.id}'),
                          tooltip: 'Delete alert',
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () => _guard(
                            context,
                            () => ref.read(alertsControllerProvider.notifier).delete(a.id),
                          ),
                        ),
                      ),
                  ],
                ),
            },
          ),
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text(
              'Alerts only fire while Xparks is open.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

class CreateAlertDialog extends ConsumerStatefulWidget {
  const CreateAlertDialog({super.key, required this.symbol});

  final MarketSymbol symbol;

  @override
  ConsumerState<CreateAlertDialog> createState() => _CreateAlertDialogState();
}

class _CreateAlertDialogState extends ConsumerState<CreateAlertDialog> {
  final _formKey = GlobalKey<FormState>();
  final _price = TextEditingController();
  final _note = TextEditingController();
  AlertCondition _condition = AlertCondition.crossingUp;
  bool _prefilled = false;

  @override
  void dispose() {
    _price.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(
      PriceAlert(
        id: '',
        symbol: widget.symbol.symbol,
        assetClass: widget.symbol.assetClass,
        condition: _condition,
        targetPrice: double.parse(_price.text.trim()),
        note: _note.text.trim(),
        createdAt: DateTime.now().toUtc(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = ref
        .watch(livePricesProvider(LivePriceRequest('alerts_form', {widget.symbol})))
        .value?[widget.symbol.symbol]
        ?.price;
    if (!_prefilled && live != null && _price.text.isEmpty) {
      _prefilled = true;
      _price.text = live.toString();
    }

    return AlertDialog(
      title: Text('New alert · ${widget.symbol.symbol}'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (live != null)
              Text('Last price: $live', style: const TextStyle(color: AppColors.textMuted)),
            DropdownButtonFormField<AlertCondition>(
              key: const Key('alert-condition'),
              initialValue: _condition,
              decoration: const InputDecoration(labelText: 'Condition'),
              items: [
                for (final e in _conditionLabels.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _condition = v ?? _condition),
            ),
            TextFormField(
              key: const Key('alert-price'),
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: const InputDecoration(labelText: 'Target price'),
              validator: (v) {
                final p = double.tryParse((v ?? '').trim());
                return (p == null || !p.isFinite || p <= 0) ? 'Enter a positive price' : null;
              },
            ),
            TextFormField(
              key: const Key('alert-note'),
              controller: _note,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('alert-create'), onPressed: _submit, child: const Text('Create')),
      ],
    );
  }
}
