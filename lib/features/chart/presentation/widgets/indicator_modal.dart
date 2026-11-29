import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xparks/core/constants/app_colors.dart';
import 'package:xparks/features/chart/domain/entities/indicator_config.dart';

/// Edits the workspace indicator list on a local copy; returns the new list on
/// Apply (null on Cancel). Rules match what `SwmChartCanvas` renders:
/// any number of EMA/SMA/BB overlays, at most one RSI pane and one Volume.
class IndicatorModal extends StatefulWidget {
  const IndicatorModal({super.key, required this.initial});

  final List<IndicatorConfig> initial;

  static Future<List<IndicatorConfig>?> show(
    BuildContext context,
    List<IndicatorConfig> initial,
  ) =>
      showDialog<List<IndicatorConfig>>(
        context: context,
        builder: (_) => IndicatorModal(initial: initial),
      );

  static const maxIndicators = 12;
  static const singletonTypes = {IndicatorType.rsi, IndicatorType.volume};

  static const defaults = {
    IndicatorType.ema: (period: 20, color: '#FF9800'),
    IndicatorType.sma: (period: 50, color: '#2962FF'),
    IndicatorType.bollingerBands: (period: 20, color: '#AB47BC'),
    IndicatorType.rsi: (period: 14, color: '#AB47BC'),
    IndicatorType.volume: (period: 1, color: '#26A69A'),
  };

  static String label(IndicatorType t) => switch (t) {
        IndicatorType.ema => 'EMA',
        IndicatorType.sma => 'SMA',
        IndicatorType.bollingerBands => 'Bollinger Bands',
        IndicatorType.rsi => 'RSI',
        IndicatorType.volume => 'Volume',
      };

  static bool hasPeriod(IndicatorType t) => t != IndicatorType.volume;

  /// Stable, unique id: `<type>_<period>` with a numeric suffix on collision.
  static String uniqueId(IndicatorType type, int period, Iterable<String> taken) {
    final base = '${type.name}_$period';
    if (!taken.contains(base)) return base;
    var n = 2;
    while (taken.contains('${base}_$n')) {
      n++;
    }
    return '${base}_$n';
  }

  static IndicatorConfig withPeriod(IndicatorConfig c, int period) => IndicatorConfig(
        id: c.id,
        type: c.type,
        period: period,
        stdDev: c.stdDev,
        colorHex: c.colorHex,
        visible: c.visible,
      );

  static IndicatorConfig withVisible(IndicatorConfig c, bool visible) => IndicatorConfig(
        id: c.id,
        type: c.type,
        period: c.period,
        stdDev: c.stdDev,
        colorHex: c.colorHex,
        visible: visible,
      );

  @override
  State<IndicatorModal> createState() => _IndicatorModalState();
}

class _IndicatorModalState extends State<IndicatorModal> {
  late List<IndicatorConfig> _items = List.of(widget.initial);

  bool _canAdd(IndicatorType t) =>
      _items.length < IndicatorModal.maxIndicators &&
      !(IndicatorModal.singletonTypes.contains(t) && _items.any((i) => i.type == t));

  void _add(IndicatorType type) {
    final d = IndicatorModal.defaults[type]!;
    setState(() {
      _items = [
        ..._items,
        IndicatorConfig(
          id: IndicatorModal.uniqueId(type, d.period, _items.map((i) => i.id)),
          type: type,
          period: d.period,
          colorHex: d.color,
        ),
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Indicators'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No indicators on this chart.', style: TextStyle(color: AppColors.textMuted)),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (var i = 0; i < _items.length; i++)
                    _IndicatorRow(
                      key: Key('indicator-row-${_items[i].id}'),
                      config: _items[i],
                      onChanged: (c) => setState(() => _items[i] = c),
                      onRemove: () => setState(() => _items = [..._items]..removeAt(i)),
                    ),
                ],
              ),
            ),
            const Divider(),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in IndicatorType.values)
                  ActionChip(
                    key: Key('indicator-add-${t.name}'),
                    avatar: const Icon(Icons.add, size: 16),
                    label: Text(IndicatorModal.label(t)),
                    onPressed: _canAdd(t) ? () => _add(t) : null,
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('indicator-apply'),
          onPressed: () => Navigator.of(context).pop(_items),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _IndicatorRow extends StatefulWidget {
  const _IndicatorRow({
    super.key,
    required this.config,
    required this.onChanged,
    required this.onRemove,
  });

  final IndicatorConfig config;
  final ValueChanged<IndicatorConfig> onChanged;
  final VoidCallback onRemove;

  @override
  State<_IndicatorRow> createState() => _IndicatorRowState();
}

class _IndicatorRowState extends State<_IndicatorRow> {
  late final _period = TextEditingController(text: '${widget.config.period}');

  @override
  void dispose() {
    _period.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.config;
    final hex = int.tryParse('FF${c.colorHex.replaceFirst('#', '')}', radix: 16) ?? 0xFF2962FF;
    return Row(
      children: [
        Container(width: 10, height: 10, color: Color(hex)),
        const SizedBox(width: 8),
        Expanded(child: Text(IndicatorModal.label(c.type))),
        if (IndicatorModal.hasPeriod(c.type))
          SizedBox(
            width: 64,
            child: TextField(
              key: Key('indicator-period-${c.id}'),
              controller: _period,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(isDense: true, labelText: 'Period'),
              onChanged: (v) {
                final p = int.tryParse(v);
                if (p != null && p >= 2 && p <= 500) {
                  widget.onChanged(IndicatorModal.withPeriod(c, p));
                }
              },
            ),
          ),
        Switch(
          key: Key('indicator-visible-${c.id}'),
          value: c.visible,
          onChanged: (v) => widget.onChanged(IndicatorModal.withVisible(c, v)),
        ),
        IconButton(
          key: Key('indicator-remove-${c.id}'),
          tooltip: 'Remove',
          icon: const Icon(Icons.close, size: 16),
          onPressed: widget.onRemove,
        ),
      ],
    );
  }
}
