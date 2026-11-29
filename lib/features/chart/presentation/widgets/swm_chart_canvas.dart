import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:swm_chart/swm_chart.dart';
import 'package:xparks/core/constants/app_colors.dart';
import 'package:xparks/features/chart/domain/entities/chart_series_type.dart';
import 'package:xparks/features/chart/domain/entities/drawing_object.dart';
import 'package:xparks/features/chart/domain/entities/drawing_point.dart';
import 'package:xparks/features/chart/domain/entities/drawing_tool_type.dart';
import 'package:xparks/features/chart/domain/entities/indicator_config.dart';
import 'package:xparks/features/chart/domain/services/indicator_calculator.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';

/// Swappable `CustomPainter`-backed 60fps chart boundary wrapping `swm_chart`.
class SwmChartCanvas extends StatefulWidget {
  const SwmChartCanvas({
    super.key,
    required this.candles,
    required this.chartType,
    required this.indicators,
    required this.drawings,
    this.activeTool = DrawingToolType.none,
    this.onDrawingCreated,
    this.onDrawingChanged,
    this.onCrosshairCandleChanged,
  });

  final List<Candle> candles;
  final ChartSeriesType chartType;
  final List<IndicatorConfig> indicators;
  final List<DrawingObject> drawings;
  final DrawingToolType activeTool;
  final ValueChanged<DrawingObject>? onDrawingCreated;
  final ValueChanged<DrawingObject>? onDrawingChanged;
  final ValueChanged<Candle?>? onCrosshairCandleChanged;

  @override
  State<SwmChartCanvas> createState() => _SwmChartCanvasState();
}

class _SwmChartCanvasState extends State<SwmChartCanvas> {
  late final ChartController _controller;
  late final DrawingEditor _drawingEditor;

  SeriesApi<SeriesData, SeriesOptions>? _mainSeries;
  ChartSeriesType? _renderedSeriesType;
  HistogramSeriesApi? _volumeSeries;
  LineSeriesApi? _rsiSeries;
  int? _rsiPaneIndex;
  final Map<String, LineSeriesApi> _overlaySeries = {};
  int _idCounter = 0;

  @override
  void initState() {
    super.initState();
    _controller = ChartController(
      options: const ChartOptions(
        layout: LayoutOptions(
          backgroundColor: AppColors.background,
          textColor: AppColors.textMuted,
          fontSize: 11,
          panes: PaneOptions(
            separatorColor: AppColors.divider,
            separatorHoverColor: Color(0x442962FF),
          ),
        ),
        grid: GridOptions(
          vertLines: GridLineOptions(color: AppColors.divider),
          horzLines: GridLineOptions(color: AppColors.divider),
        ),
        rightPriceScale: PriceScaleOptions(
          borderColor: AppColors.divider,
          textColor: AppColors.textMuted,
        ),
        timeScale: TimeScaleOptions(
          borderColor: AppColors.divider,
          timeVisible: true,
          secondsVisible: false,
          rightOffset: 6,
        ),
        crosshair: CrosshairOptions(
          mode: CrosshairMode.normal,
          vertLine: CrosshairLineOptions(
            color: AppColors.textMuted,
            labelBackgroundColor: AppColors.surfaceElevated,
          ),
          horzLine: CrosshairLineOptions(
            color: AppColors.textMuted,
            labelBackgroundColor: AppColors.surfaceElevated,
          ),
        ),
      ),
    );

    _drawingEditor = DrawingEditor(
      _controller,
      newId: () =>
          'd_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}_${++_idCounter}',
      onCreated: (d) => _emitDrawing(d, widget.onDrawingCreated),
      onChanged: (d) => _emitDrawing(d, widget.onDrawingChanged),
    );

    _controller.subscribeCrosshairMove(_onCrosshairMove);
    _syncAll();
  }

  @override
  void didUpdateWidget(covariant SwmChartCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    final chartTypeChanged = oldWidget.chartType != widget.chartType;
    final candlesChanged = !listEquals(oldWidget.candles, widget.candles);
    final indicatorsChanged =
        !listEquals(oldWidget.indicators, widget.indicators);
    final drawingsChanged = !listEquals(oldWidget.drawings, widget.drawings);

    if (chartTypeChanged || candlesChanged) {
      _syncMainSeries();
    }
    if (candlesChanged || indicatorsChanged) {
      _syncVolume();
      _syncOverlays();
      _syncRsiPane();
    }
    if (drawingsChanged ||
        (oldWidget.candles.isEmpty && widget.candles.isNotEmpty)) {
      _syncDrawings();
    }
    if (oldWidget.activeTool != widget.activeTool) {
      _applyDrawingTool(widget.activeTool);
    }
  }

  @override
  void dispose() {
    _controller.unsubscribeCrosshairMove(_onCrosshairMove);
    _drawingEditor.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _syncAll() {
    _syncMainSeries();
    _syncVolume();
    _syncOverlays();
    _syncRsiPane();
    _syncDrawings();
    _applyDrawingTool(widget.activeTool);
  }

  void _syncMainSeries() {
    if (_renderedSeriesType != widget.chartType || _mainSeries == null) {
      if (_mainSeries != null) {
        _controller.removeSeries(_mainSeries!);
      }
      _renderedSeriesType = widget.chartType;
      _mainSeries = switch (widget.chartType) {
        ChartSeriesType.candlestick => _controller.addCandlestickSeries(
            const CandlestickSeriesOptions(
              upColor: AppColors.bullish,
              downColor: AppColors.bearish,
              borderUpColor: AppColors.bullish,
              borderDownColor: AppColors.bearish,
              wickUpColor: AppColors.bullish,
              wickDownColor: AppColors.bearish,
            ),
          ),
        ChartSeriesType.line => _controller.addLineSeries(
            const LineSeriesOptions(
              color: AppColors.accent,
              lineWidth: 2,
            ),
          ),
        ChartSeriesType.area => _controller.addAreaSeries(
            const AreaSeriesOptions(
              lineColor: AppColors.accent,
              topColor: Color(0x552962FF),
              bottomColor: Color(0x002962FF),
              lineWidth: 2,
            ),
          ),
      };
    }

    final series = _mainSeries!;
    if (widget.candles.isEmpty) {
      series.setData(const []);
      return;
    }

    final data = switch (widget.chartType) {
      ChartSeriesType.candlestick => [
          for (final c in widget.candles)
            CandlestickData(
              time: c.timeSec,
              open: c.open,
              high: c.high,
              low: c.low,
              close: c.close,
            ),
        ],
      ChartSeriesType.line => [
          for (final c in widget.candles)
            LineData(time: c.timeSec, value: c.close),
        ],
      ChartSeriesType.area => [
          for (final c in widget.candles)
            AreaData(time: c.timeSec, value: c.close),
        ],
    };

    series.syncData(data);
  }

  void _syncVolume() {
    final showVolume = widget.indicators
        .any((i) => i.type == IndicatorType.volume && i.visible);

    if (!showVolume || widget.candles.isEmpty) {
      if (_volumeSeries != null) {
        _controller.removeSeries(_volumeSeries!);
        _volumeSeries = null;
      }
      return;
    }

    if (_volumeSeries == null) {
      _volumeSeries = _controller.addHistogramSeries(
        const HistogramSeriesOptions(
          priceScaleId: 'volume',
          priceFormat: PriceFormat.volume(),
          lastValueVisible: false,
          priceLineVisible: false,
        ),
      );
      _controller.priceScale('volume', 0).applyOptions(
            const PriceScaleOptions(
              visible: false,
              scaleMargins: ScaleMargins(top: 0.8, bottom: 0.0),
            ),
          );
    }

    _volumeSeries!.syncData([
      for (final c in widget.candles)
        HistogramData(
          time: c.timeSec,
          value: c.volume,
          color: c.close >= c.open
              ? const Color(0x5526A69A)
              : const Color(0x55EF5350),
        ),
    ]);
  }

  void _syncOverlays() {
    final activeOverlayKeys = <String>{};

    for (final ind in widget.indicators) {
      if (!ind.visible) continue;
      final baseColor = _parseHexColor(ind.colorHex);

      if (ind.type == IndicatorType.ema || ind.type == IndicatorType.sma) {
        final key = ind.id;
        activeOverlayKeys.add(key);
        final pts = ind.type == IndicatorType.ema
            ? IndicatorCalculator.ema(widget.candles, ind.period)
            : IndicatorCalculator.sma(widget.candles, ind.period);
        _setOverlayPoints(key, baseColor, pts);
      } else if (ind.type == IndicatorType.bollingerBands) {
        final bb = IndicatorCalculator.bollingerBands(
          widget.candles,
          period: ind.period,
          multiplier: ind.stdDev,
        );
        final kUpper = '${ind.id}_u';
        final kMid = '${ind.id}_m';
        final kLow = '${ind.id}_l';
        activeOverlayKeys.addAll([kUpper, kMid, kLow]);
        _setOverlayPoints(
          kUpper,
          baseColor,
          [for (final b in bb) IndicatorPoint(b.timeSec, b.upper)],
        );
        _setOverlayPoints(
          kMid,
          baseColor.withValues(alpha: 0.65),
          [for (final b in bb) IndicatorPoint(b.timeSec, b.middle)],
        );
        _setOverlayPoints(
          kLow,
          baseColor,
          [for (final b in bb) IndicatorPoint(b.timeSec, b.lower)],
        );
      }
    }

    final staleKeys = _overlaySeries.keys
        .where((k) => !activeOverlayKeys.contains(k))
        .toList();
    for (final k in staleKeys) {
      final api = _overlaySeries.remove(k);
      if (api != null) _controller.removeSeries(api);
    }
  }

  void _setOverlayPoints(
    String key,
    Color color,
    List<IndicatorPoint> points,
  ) {
    final series = _overlaySeries.putIfAbsent(
      key,
      () => _controller.addLineSeries(
        LineSeriesOptions(
          color: color,
          lineWidth: 1.5,
          lastValueVisible: false,
          priceLineVisible: false,
        ),
      ),
    );
    series.applyOptions(
      LineSeriesOptions(
        color: color,
        lineWidth: 1.5,
        lastValueVisible: false,
        priceLineVisible: false,
      ),
    );
    series.syncData([
      for (final p in points) LineData(time: p.timeSec, value: p.value),
    ]);
  }

  void _syncRsiPane() {
    final rsiCfg = widget.indicators
        .where((i) => i.type == IndicatorType.rsi && i.visible)
        .firstOrNull;

    if (rsiCfg == null || widget.candles.isEmpty) {
      if (_rsiPaneIndex != null) {
        _controller.removePane(_rsiPaneIndex!);
        _rsiPaneIndex = null;
        _rsiSeries = null;
      }
      return;
    }

    if (_rsiPaneIndex == null) {
      final pane = _controller.addPane();
      pane.setStretchFactor(0.28);
      _rsiPaneIndex = pane.paneIndex();
      _rsiSeries = pane.addLineSeries(
        LineSeriesOptions(
          color: _parseHexColor(rsiCfg.colorHex),
          lineWidth: 1.5,
          priceLineVisible: false,
        ),
      );
      _rsiSeries!.createPriceLine(
        const PriceLineOptions(
          price: 70,
          color: AppColors.bearish,
          lineStyle: LineStyle.dashed,
          axisLabelVisible: true,
        ),
      );
      _rsiSeries!.createPriceLine(
        const PriceLineOptions(
          price: 30,
          color: AppColors.bullish,
          lineStyle: LineStyle.dashed,
          axisLabelVisible: true,
        ),
      );
    }

    final pts = IndicatorCalculator.rsi(widget.candles, period: rsiCfg.period);
    _rsiSeries!.syncData([
      for (final p in pts) LineData(time: p.timeSec, value: p.value),
    ]);
  }

  void _syncDrawings() {
    if (widget.candles.isEmpty) {
      _drawingEditor.layer.drawings = const [];
      return;
    }
    final ts = _controller.timeScale();
    final mapped = <Drawing>[];
    for (final d in widget.drawings) {
      if (d.points.isEmpty) continue;
      final anchors = <DrawingAnchor>[];
      var placeable = true;
      for (final pt in d.points) {
        final logical = ts.timeToLogical(pt.timeSec);
        if (logical == null) {
          placeable = false;
          break;
        }
        anchors.add(DrawingAnchor(logical, pt.price));
      }
      if (!placeable) continue;
      final style = DrawingStyle(
        color: _parseHexColor(d.colorHex),
        lineWidth: d.lineWidth,
      );
      switch (d.type) {
        case DrawingToolType.horizontalLine:
          mapped.add(
            HorizontalLineDrawing(id: d.id, anchors: anchors, style: style),
          );
        case DrawingToolType.trendline:
          if (anchors.length >= 2) {
            mapped.add(
              TrendLineDrawing(id: d.id, anchors: anchors, style: style),
            );
          }
        case DrawingToolType.fibonacci:
          if (anchors.length >= 2) {
            mapped.add(
              FibRetracementDrawing(id: d.id, anchors: anchors, style: style),
            );
          }
        case DrawingToolType.none:
          break;
      }
    }
    _drawingEditor.layer.drawings = mapped;
  }

  void _applyDrawingTool(DrawingToolType tool) {
    _drawingEditor.tool = switch (tool) {
      DrawingToolType.none => null,
      DrawingToolType.horizontalLine => (id, anchors) => HorizontalLineDrawing(
            id: id,
            anchors: anchors,
            style: const DrawingStyle(color: AppColors.accent, lineWidth: 1.5),
          ),
      DrawingToolType.trendline => (id, anchors) => TrendLineDrawing(
            id: id,
            anchors: anchors,
            style: const DrawingStyle(color: AppColors.bullish, lineWidth: 1.5),
          ),
      DrawingToolType.fibonacci => (id, anchors) => FibRetracementDrawing(
            id: id,
            anchors: anchors,
            style: const DrawingStyle(color: AppColors.warning, lineWidth: 1.0),
          ),
    };
  }

  void _emitDrawing(Drawing d, ValueChanged<DrawingObject>? cb) {
    if (cb == null) return;
    final ts = _controller.timeScale();
    final toolType = switch (d) {
      HorizontalLineDrawing() => DrawingToolType.horizontalLine,
      TrendLineDrawing() => DrawingToolType.trendline,
      FibRetracementDrawing() => DrawingToolType.fibonacci,
      _ => DrawingToolType.none,
    };
    if (toolType == DrawingToolType.none) return;

    final pts = [
      for (final a in d.anchors)
        DrawingPoint(ts.logicalToTime(a.logical)?.round() ?? 0, a.price),
    ];
    final hex =
        '#${(d.style.color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    cb(
      DrawingObject(
        id: d.id.toString(),
        type: toolType,
        points: pts,
        colorHex: hex,
        lineWidth: d.style.lineWidth,
      ),
    );
  }

  void _onCrosshairMove(ChartEventParams params) {
    final cb = widget.onCrosshairCandleChanged;
    if (cb == null) return;
    final time = params.time;
    if (time == null || widget.candles.isEmpty) {
      cb(null);
      return;
    }
    final match = widget.candles.where((c) => c.timeSec == time).firstOrNull;
    cb(match);
  }

  static Color _parseHexColor(String hex) {
    final cleaned = hex.replaceFirst('#', '').toUpperCase();
    final value = int.tryParse(
          cleaned.length == 6 ? 'FF$cleaned' : cleaned,
          radix: 16,
        ) ??
        0xFF2962FF;
    return Color(value);
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.background,
      child: SwmChart(
        controller: _controller,
        semanticsLabel: 'Xparks Financial Chart',
      ),
    );
  }
}
