import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../../domain/entities/chart_workspace.dart';
import '../../domain/entities/drawing_object.dart';
import '../../domain/entities/indicator_config.dart';

/// Cross-platform deterministic canonical JSON encoder and SHA-256 hasher
/// matching `API_CONTRACTS.md` §3.1 (identical output on Dart VM and Web JS).
abstract final class CanonicalJson {
  static String formatNumber(num value) {
    if (value == 0) return '0';
    var s = value.toDouble().toStringAsFixed(8);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '');
      if (s.endsWith('.')) {
        s = s.substring(0, s.length - 1);
      }
    }
    return s == '-0' ? '0' : s;
  }

  static String encodeWorkspace(ChartWorkspace workspace) {
    final sortedDrawings = [...workspace.drawings]
      ..sort((a, b) => a.id.compareTo(b.id));
    final sortedIndicators = [...workspace.indicators]
      ..sort((a, b) => a.id.compareTo(b.id));

    final sb = StringBuffer()
      ..write('{"tf":')
      ..write(jsonEncode(workspace.timeframe.label))
      ..write(',"ct":')
      ..write(jsonEncode(workspace.chartType.name))
      ..write(',"d":[')
      ..write(sortedDrawings.map(_encodeDrawing).join(','))
      ..write('],"i":[')
      ..write(sortedIndicators.map(_encodeIndicator).join(','))
      ..write(']}');

    return sb.toString();
  }

  static String hashWorkspace(ChartWorkspace workspace) {
    final canonical = encodeWorkspace(workspace);
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  static String _encodeDrawing(DrawingObject d) {
    final pts = d.points
        .map((pt) => '[${formatNumber(pt.timeSec)},${formatNumber(pt.price)}]')
        .join(',');
    return '{"id":${jsonEncode(d.id)},'
        '"t":${jsonEncode(d.type.code)},'
        '"p":[$pts],'
        '"c":${jsonEncode(d.colorHex.toUpperCase())},'
        '"w":${formatNumber(d.lineWidth)}}';
  }

  static String _encodeIndicator(IndicatorConfig ind) {
    return '{"id":${jsonEncode(ind.id)},'
        '"type":${jsonEncode(ind.type.name)},'
        '"period":${formatNumber(ind.period)},'
        '"sd":${formatNumber(ind.stdDev)},'
        '"c":${jsonEncode(ind.colorHex.toUpperCase())},'
        '"v":${ind.visible}}';
  }
}
