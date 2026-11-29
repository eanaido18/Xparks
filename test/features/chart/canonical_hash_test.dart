import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/features/chart/data/dto/canonical_json.dart';
import 'package:xparks/features/chart/domain/entities/chart_series_type.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/chart/domain/entities/drawing_object.dart';
import 'package:xparks/features/chart/domain/entities/drawing_point.dart';
import 'package:xparks/features/chart/domain/entities/drawing_tool_type.dart';
import 'package:xparks/features/chart/domain/entities/indicator_config.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

void main() {
  group('CanonicalJson cross-platform determinism', () {
    test('normalizes whole doubles, trailing zeros, and negative zero', () {
      expect(CanonicalJson.formatNumber(1.0), '1');
      expect(CanonicalJson.formatNumber(95400.50000000), '95400.5');
      expect(CanonicalJson.formatNumber(2.0), '2');
      expect(CanonicalJson.formatNumber(-0.0), '0');
      expect(CanonicalJson.formatNumber(0.00012345), '0.00012345');
    });

    test('produces exact canonical string and golden SHA-256 regardless of input order or color case', () {
      final wsA = ChartWorkspace(
        symbol: 'BTCUSDT',
        assetClass: AssetClass.crypto,
        timeframe: Timeframe.h1,
        chartType: ChartSeriesType.candlestick,
        drawings: const [
          DrawingObject(
            id: 'd_02',
            type: DrawingToolType.trendline,
            points: [
              DrawingPoint(1732700000, 92000.0),
              DrawingPoint(1732850000, 96100.0),
            ],
            colorHex: '#26a69a',
            lineWidth: 2.0,
          ),
          DrawingObject(
            id: 'd_01',
            type: DrawingToolType.horizontalLine,
            points: [DrawingPoint(1732800000, 95400.5)],
            colorHex: '#2962ff',
            lineWidth: 1.0,
          ),
        ],
        indicators: const [
          IndicatorConfig(
            id: 'rsi_14',
            type: IndicatorType.rsi,
            period: 14,
            stdDev: 2.0,
            colorHex: '#ab47bc',
            visible: true,
          ),
          IndicatorConfig(
            id: 'ema_20',
            type: IndicatorType.ema,
            period: 20,
            stdDev: 2.0,
            colorHex: '#ff9800',
            visible: true,
          ),
        ],
        payloadHash: '',
        updatedAt: DateTime.utc(2026, 11, 29),
      );

      final wsB = ChartWorkspace(
        symbol: 'BTCUSDT',
        assetClass: AssetClass.crypto,
        timeframe: Timeframe.h1,
        chartType: ChartSeriesType.candlestick,
        drawings: wsA.drawings.reversed.toList(),
        indicators: wsA.indicators.reversed.toList(),
        payloadHash: '',
        updatedAt: DateTime.utc(2026, 11, 29, 5),
      );

      const expectedCanonical =
          '{"tf":"1H","ct":"candlestick",'
          '"d":['
          '{"id":"d_01","t":"hl","p":[[1732800000,95400.5]],"c":"#2962FF","w":1},'
          '{"id":"d_02","t":"tl","p":[[1732700000,92000],[1732850000,96100]],"c":"#26A69A","w":2}'
          '],'
          '"i":['
          '{"id":"ema_20","type":"ema","period":20,"sd":2,"c":"#FF9800","v":true},'
          '{"id":"rsi_14","type":"rsi","period":14,"sd":2,"c":"#AB47BC","v":true}'
          ']}';

      const expectedGoldenSha =
          '4ba9a51bd13900cbd24f98e72e4ac89cbbb983ab4cc1590e26a65cfa16af4bc5';

      expect(CanonicalJson.encodeWorkspace(wsA), expectedCanonical);
      expect(CanonicalJson.encodeWorkspace(wsB), expectedCanonical);
      expect(CanonicalJson.hashWorkspace(wsA), expectedGoldenSha);
      expect(CanonicalJson.hashWorkspace(wsB), expectedGoldenSha);
    });
  });
}
