import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';
import 'drawing_point.dart';
import 'drawing_tool_type.dart';

@immutable
class DrawingObject extends Equatable {
  final String id;
  final DrawingToolType type;
  final List<DrawingPoint> points;
  final String colorHex;
  final double lineWidth;

  const DrawingObject({
    required this.id,
    required this.type,
    required this.points,
    this.colorHex = '#2962FF',
    this.lineWidth = 1.5,
  });

  @override
  List<Object?> get props => [id, type, points, colorHex, lineWidth];
}
