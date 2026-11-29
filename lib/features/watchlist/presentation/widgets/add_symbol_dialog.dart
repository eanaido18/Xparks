import 'package:flutter/material.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';

/// Manual symbol entry. Replaced by MarketDataRepository.searchSymbols at CP-3.
class AddSymbolDialog extends StatefulWidget {
  const AddSymbolDialog({super.key});

  static Future<MarketSymbol?> show(BuildContext context) =>
      showDialog<MarketSymbol>(context: context, builder: (_) => const AddSymbolDialog());

  static final symbolPattern = RegExp(r'^[A-Z0-9./:-]{1,20}$');

  static String exchangeFor(AssetClass assetClass) => switch (assetClass) {
        AssetClass.crypto => 'BINANCE',
        AssetClass.stock => 'US',
        AssetClass.forex => 'FOREX',
      };

  @override
  State<AddSymbolDialog> createState() => _AddSymbolDialogState();
}

class _AddSymbolDialogState extends State<AddSymbolDialog> {
  final _formKey = GlobalKey<FormState>();
  final _symbol = TextEditingController();
  AssetClass _assetClass = AssetClass.crypto;

  @override
  void dispose() {
    _symbol.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final code = _symbol.text.trim().toUpperCase();
    Navigator.of(context).pop(
      MarketSymbol(
        symbol: code,
        displayName: code,
        assetClass: _assetClass,
        exchange: AddSymbolDialog.exchangeFor(_assetClass),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add symbol'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<AssetClass>(
              segments: const [
                ButtonSegment(value: AssetClass.crypto, label: Text('Crypto')),
                ButtonSegment(value: AssetClass.stock, label: Text('Stock')),
                ButtonSegment(value: AssetClass.forex, label: Text('Forex')),
              ],
              selected: {_assetClass},
              onSelectionChanged: (s) => setState(() => _assetClass = s.first),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _symbol,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Symbol',
                hintText: switch (_assetClass) {
                  AssetClass.crypto => 'BTCUSDT',
                  AssetClass.stock => 'AAPL',
                  AssetClass.forex => 'EUR/USD',
                },
              ),
              onFieldSubmitted: (_) => _submit(),
              validator: (v) => AddSymbolDialog.symbolPattern
                      .hasMatch((v ?? '').trim().toUpperCase())
                  ? null
                  : 'Use A–Z, 0–9 and . / : - (max 20)',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }
}
