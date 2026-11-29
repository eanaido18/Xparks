import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xparks/features/chart/domain/entities/drawing_tool_type.dart';

/// Public contract (API_CONTRACTS.md §5, owner: Claude): the drawing tool
/// currently armed on the chart. Consumed by `DrawingToolbar` and passed to
/// `ChartScreen(activeTool: ...)` / `SwmChartCanvas` at CP-3.
final activeDrawingToolProvider =
    NotifierProvider<DrawingToolNotifier, DrawingToolType>(DrawingToolNotifier.new);

class DrawingToolNotifier extends Notifier<DrawingToolType> {
  @override
  DrawingToolType build() => DrawingToolType.none;

  /// Selecting the armed tool again disarms it (back to the cursor).
  void toggle(DrawingToolType tool) => state = state == tool ? DrawingToolType.none : tool;

  void select(DrawingToolType tool) => state = tool;

  /// Call from `onDrawingCreated` so one click places one drawing.
  void completeDrawing() => state = DrawingToolType.none;
}
