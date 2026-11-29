import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:xparks/core/constants/app_colors.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/chart/presentation/controllers/active_symbol_controller.dart';
import 'package:xparks/features/market_data/domain/entities/live_price_request.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/market_data/presentation/providers/live_price_providers.dart';
import 'package:xparks/features/paper_trading/data/paper_engine.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_order.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_position.dart';
import 'package:xparks/features/paper_trading/presentation/providers/paper_trading_providers.dart';

/// Paper Trading ($10,000 virtual): account summary, market order ticket for
/// the active chart symbol, open positions with live PnL, recent orders.
class PaperTradingPanel extends ConsumerWidget {
  const PaperTradingPanel({super.key});

  static final _usd = NumberFormat.currency(symbol: r'$', decimalDigits: 2);

  static String money(double v) => _usd.format(v);

  static String signedMoney(double v) => '${v >= 0 ? '+' : '-'}${_usd.format(v.abs())}';

  static String qty(double v) {
    final s = v.toStringAsFixed(8);
    return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accountAsync = ref.watch(paperTradingControllerProvider);
    final active = ref.watch(activeSymbolProvider);
    final account = accountAsync.value;

    final symbols = <MarketSymbol>{
      active,
      for (final p in account?.positions ?? const <PaperPosition>[])
        MarketSymbol(
          symbol: p.symbol,
          displayName: p.symbol,
          assetClass: p.assetClass,
          exchange: '',
        ),
    };
    final ticks = ref
            .watch(livePricesProvider(LivePriceRequest(kPaperTradingPriceConsumerId, symbols)))
            .value ??
        const <String, TickerTick>{};
    final lastPrices = {for (final e in ticks.entries) e.key: e.value.price};

    return Material(
      color: AppColors.surface,
      child: switch (accountAsync) {
        AsyncError(:final error) when account == null => _CenteredMessage(
            error is Failure ? error.message : 'Could not load paper account',
            onRetry: () => ref.invalidate(paperTradingControllerProvider),
          ),
        _ when account == null => const Center(child: CircularProgressIndicator()),
        _ => ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _Summary(account: account, lastPrices: lastPrices),
              const SizedBox(height: 12),
              _OrderTicket(symbol: active, price: lastPrices[active.symbol]),
              const SizedBox(height: 12),
              _Positions(account: account, lastPrices: lastPrices),
              const SizedBox(height: 12),
              _RecentOrders(orders: account.orders),
            ],
          ),
      },
    );
  }
}

Future<void> _guard(BuildContext context, Future<void> Function() action, {String? success}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await action();
    if (success != null) _toast(messenger, success);
  } on Failure catch (f) {
    _toast(messenger, _friendly(f));
  }
}

/// Replaces the current toast instead of queueing stale ones behind it.
void _toast(ScaffoldMessengerState? messenger, String text) => messenger
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

String _friendly(Failure f) => switch (f) {
      InsufficientFundsFailure() => 'Not enough virtual cash for this order.',
      InsufficientPositionFailure() => 'You do not hold enough of this symbol to sell.',
      _ => f.message,
    };

class _Summary extends ConsumerWidget {
  const _Summary({required this.account, required this.lastPrices});

  final PaperAccount account;
  final Map<String, double> lastPrices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final equity = PaperPnl.equity(account, lastPrices);
    final initial = account.portfolio.initialBalance;
    final total = equity - initial;
    final isGuest = ref.watch(isGuestProvider);

    return Row(
      children: [
        // Wraps onto extra lines on narrow phones instead of overflowing.
        Expanded(
          child: Wrap(
            spacing: 20,
            runSpacing: 6,
            children: [
              _Stat('Cash', PaperTradingPanel.money(account.portfolio.cashBalance), key: const Key('paper-cash')),
              _Stat('Equity', PaperTradingPanel.money(equity), key: const Key('paper-equity')),
              _Stat(
                'Total P&L',
                PaperTradingPanel.signedMoney(total),
                color: total >= 0 ? AppColors.bullish : AppColors.bearish,
                key: const Key('paper-total-pnl'),
              ),
            ],
          ),
        ),
        if (isGuest)
          const Tooltip(
            message: 'Guest account: stored on this device only',
            child: Icon(Icons.phone_android, size: 16, color: AppColors.textMuted),
          ),
        TextButton(
          key: const Key('paper-reset'),
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Reset paper account?'),
                content: const Text(
                  r'All positions and order history are deleted and cash returns to $10,000. This cannot be undone.',
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset')),
                ],
              ),
            );
            if (ok != true || !context.mounted) return;
            await _guard(
              context,
              () => ref.read(paperTradingControllerProvider.notifier).resetAccount(),
              success: r'Paper account reset to $10,000',
            );
          },
          child: const Text('Reset'),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {super.key, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
          Text(
            value,
            style: TextStyle(
              color: color ?? AppColors.textPrimary,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
}

class _OrderTicket extends ConsumerStatefulWidget {
  const _OrderTicket({required this.symbol, required this.price});

  final MarketSymbol symbol;
  final double? price;

  @override
  ConsumerState<_OrderTicket> createState() => _OrderTicketState();
}

class _OrderTicketState extends ConsumerState<_OrderTicket> {
  final _qty = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  double? get _parsedQty {
    final v = double.tryParse(_qty.text.trim());
    return (v == null || !v.isFinite || v <= 0) ? null : v;
  }

  Future<void> _submit(OrderSide side) async {
    final quantity = _parsedQty;
    final price = widget.price;
    if (quantity == null || price == null) return;
    setState(() => _busy = true);
    await _guard(
      context,
      () async {
        final order = await ref.read(paperTradingControllerProvider.notifier).placeMarketOrder(
              symbol: widget.symbol,
              side: side,
              quantity: quantity,
              price: price,
            );
        if (mounted) _qty.clear();
        if (!mounted) return;
        _toast(
          ScaffoldMessenger.maybeOf(context),
          '${order.side == OrderSide.buy ? 'Bought' : 'Sold'} ${PaperTradingPanel.qty(order.quantity)} '
          '${order.symbol} @ ${PaperTradingPanel.money(order.executionPrice)}',
        );
      },
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final price = widget.price;
    final quantity = _parsedQty;
    final canTrade = !_busy && price != null && quantity != null;

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.symbol.symbol, style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(
          price == null ? 'Waiting for live price…' : 'Market ${PaperTradingPanel.money(price)}',
          key: const Key('paper-ticket-price'),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
      ),
      // Below 420px the symbol/price line sits above the quantity + buttons row.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final qtyField = TextField(
            key: const Key('paper-qty'),
            controller: _qty,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: InputDecoration(
              isDense: true,
              labelText: 'Quantity',
              helperText: (price != null && quantity != null)
                  ? '≈ ${PaperTradingPanel.money(price * quantity)}'
                  : null,
            ),
            onChanged: (_) => setState(() {}),
          );
          final buttons = [
            const SizedBox(width: 8),
            FilledButton(
              key: const Key('paper-buy'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.bullish),
              onPressed: canTrade ? () => _submit(OrderSide.buy) : null,
              child: const Text('Buy'),
            ),
            const SizedBox(width: 6),
            FilledButton(
              key: const Key('paper-sell'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.bearish),
              onPressed: canTrade ? () => _submit(OrderSide.sell) : null,
              child: const Text('Sell'),
            ),
          ];
          if (constraints.maxWidth < 420) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: 8),
                Row(children: [Expanded(child: qtyField), ...buttons]),
              ],
            );
          }
          return Row(
            children: [Expanded(child: info), SizedBox(width: 110, child: qtyField), ...buttons],
          );
        },
      ),
    );
  }
}

class _Positions extends ConsumerWidget {
  const _Positions({required this.account, required this.lastPrices});

  final PaperAccount account;
  final Map<String, double> lastPrices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (account.positions.isEmpty) {
      return const Text('No open positions.', style: TextStyle(color: AppColors.textMuted));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Open positions', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
        for (final p in account.positions)
          _PositionRow(
            key: Key('position-${p.symbol}'),
            position: p,
            lastPrice: lastPrices[p.symbol],
            onClose: () => _guard(
              context,
              () async {
                final price = lastPrices[p.symbol];
                if (price == null) {
                  throw const ValidationFailure('No live price yet for this symbol');
                }
                await ref.read(paperTradingControllerProvider.notifier).placeMarketOrder(
                      symbol: MarketSymbol(
                        symbol: p.symbol,
                        displayName: p.symbol,
                        assetClass: p.assetClass,
                        exchange: '',
                      ),
                      side: OrderSide.sell,
                      quantity: p.quantity,
                      price: price,
                    );
              },
              success: 'Closed ${p.symbol}',
            ),
          ),
      ],
    );
  }
}

class _PositionRow extends StatelessWidget {
  const _PositionRow({
    super.key,
    required this.position,
    required this.lastPrice,
    required this.onClose,
  });

  final PaperPosition position;
  final double? lastPrice;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final last = lastPrice;
    final pnl = last == null ? null : PaperPnl.unrealized(position, last);
    final pct = last == null ? null : PaperPnl.unrealizedPercent(position, last);
    final color = pnl == null
        ? AppColors.textMuted
        : (pnl >= 0 ? AppColors.bullish : AppColors.bearish);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(position.symbol, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(flex: 3, child: Text(PaperTradingPanel.qty(position.quantity))),
          Expanded(flex: 3, child: Text('@ ${PaperTradingPanel.money(position.avgEntryPrice)}')),
          Expanded(
            flex: 4,
            child: Text(
              pnl == null
                  ? '—'
                  : '${PaperTradingPanel.signedMoney(pnl)} (${pct! >= 0 ? '+' : ''}${pct.toStringAsFixed(2)}%)',
              key: Key('pnl-${position.symbol}'),
              textAlign: TextAlign.right,
              style: TextStyle(color: color),
            ),
          ),
          IconButton(
            key: Key('close-${position.symbol}'),
            tooltip: 'Close position at market',
            icon: const Icon(Icons.close, size: 16),
            onPressed: last == null ? null : onClose,
          ),
        ],
      ),
    );
  }
}

class _RecentOrders extends StatelessWidget {
  const _RecentOrders({required this.orders});

  final List<PaperOrder> orders;

  static final _time = DateFormat('MMM d HH:mm');

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Recent orders', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
        for (final o in orders.take(10))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              '${_time.format(o.createdAt.toLocal())}  ${o.side == OrderSide.buy ? 'BUY ' : 'SELL'} '
              '${PaperTradingPanel.qty(o.quantity)} ${o.symbol} @ ${PaperTradingPanel.money(o.executionPrice)}',
              style: TextStyle(
                fontSize: 12,
                color: o.side == OrderSide.buy ? AppColors.bullish : AppColors.bearish,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
      ],
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage(this.text, {this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, style: const TextStyle(color: AppColors.textMuted)),
            if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      );
}
