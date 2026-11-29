import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';
import '../../../market_data/domain/entities/asset_class.dart';
import '../../../market_data/domain/entities/timeframe.dart';
import 'chart_series_type.dart';
import 'drawing_object.dart';
import 'indicator_config.dart';

@immutable
class ChartWorkspace extends Equatable {
  final String symbol;
  final AssetClass assetClass;
  final Timeframe timeframe;
  final ChartSeriesType chartType;
  final List<DrawingObject> drawings;
  final List<IndicatorConfig> indicators;
  final String payloadHash;
  final int version;
  final bool isDirty;
  final DateTime updatedAt;

  const ChartWorkspace({
    required this.symbol,
    required this.assetClass,
    required this.timeframe,
    required this.chartType,
    required this.drawings,
    required this.indicators,
    required this.payloadHash,
    this.version = 0,
    this.isDirty = false,
    required this.updatedAt,
  });

  ChartWorkspace copyWith({
    Timeframe? timeframe,
    ChartSeriesType? chartType,
    List<DrawingObject>? drawings,
    List<IndicatorConfig>? indicators,
    String? payloadHash,
    int? version,
    bool? isDirty,
    DateTime? updatedAt,
  }) {
    return ChartWorkspace(
      symbol: symbol,
      assetClass: assetClass,
      timeframe: timeframe ?? this.timeframe,
      chartType: chartType ?? this.chartType,
      drawings: drawings ?? this.drawings,
      indicators: indicators ?? this.indicators,
      payloadHash: payloadHash ?? this.payloadHash,
      version: version ?? this.version,
      isDirty: isDirty ?? this.isDirty,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
        symbol,
        assetClass,
        timeframe,
        chartType,
        drawings,
        indicators,
        payloadHash,
        version,
        isDirty,
        updatedAt,
      ];
}
