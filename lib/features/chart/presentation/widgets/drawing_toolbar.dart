import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xparks/core/constants/app_colors.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/chart/domain/entities/drawing_tool_type.dart';
import 'package:xparks/features/chart/presentation/controllers/workspace_sync_controller.dart';
import 'package:xparks/features/chart/presentation/widgets/drawing_tool_provider.dart';
import 'package:xparks/features/chart/presentation/widgets/indicator_modal.dart';

/// 48px left toolbar: cursor / horizontal line / trend line / Fibonacci,
/// clear drawings, and the indicator modal. Goes into `ChartScreen(leftToolbar:)`.
class DrawingToolbar extends ConsumerWidget {
  const DrawingToolbar({super.key});

  static const tools = [
    (tool: DrawingToolType.none, icon: Icons.near_me_outlined, tip: 'Cursor'),
    (tool: DrawingToolType.horizontalLine, icon: Icons.horizontal_rule, tip: 'Horizontal line'),
    (tool: DrawingToolType.trendline, icon: Icons.show_chart, tip: 'Trend line'),
    (tool: DrawingToolType.fibonacci, icon: Icons.stacked_line_chart, tip: 'Fibonacci retracement'),
  ];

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
    final active = ref.watch(activeDrawingToolProvider);
    final workspace = ref.watch(activeWorkspaceProvider).value;
    final hasDrawings = workspace?.drawings.isNotEmpty ?? false;

    return Material(
      color: AppColors.surface,
      child: Column(
        children: [
          const SizedBox(height: 8),
          for (final t in tools)
            _ToolButton(
              key: Key('tool-${t.tool.code}'),
              icon: t.icon,
              tooltip: t.tip,
              selected: active == t.tool,
              onPressed: () => t.tool == DrawingToolType.none
                  ? ref.read(activeDrawingToolProvider.notifier).select(DrawingToolType.none)
                  : ref.read(activeDrawingToolProvider.notifier).toggle(t.tool),
            ),
          const Divider(height: 16, indent: 8, endIndent: 8),
          _ToolButton(
            key: const Key('tool-indicators'),
            icon: Icons.functions,
            tooltip: 'Indicators',
            onPressed: workspace == null
                ? null
                : () => _guard(context, () async {
                      final result = await IndicatorModal.show(context, workspace.indicators);
                      if (result != null) {
                        await ref.read(activeWorkspaceProvider.notifier).setIndicators(result);
                      }
                    }),
          ),
          _ToolButton(
            key: const Key('tool-clear'),
            icon: Icons.delete_sweep_outlined,
            tooltip: 'Remove all drawings',
            onPressed: !hasDrawings
                ? null
                : () => _guard(context, () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Remove all drawings?'),
                          content: Text('All drawings on ${workspace!.symbol} will be deleted.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
                          ],
                        ),
                      );
                      if (ok == true) {
                        await ref.read(activeWorkspaceProvider.notifier).clearDrawings();
                      }
                    }),
          ),
        ],
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: IconButton(
          tooltip: tooltip,
          isSelected: selected,
          icon: Icon(icon, size: 20),
          color: selected ? AppColors.accent : AppColors.textMuted,
          style: IconButton.styleFrom(
            backgroundColor: selected ? AppColors.accent.withValues(alpha: 0.18) : null,
          ),
          onPressed: onPressed,
        ),
      );
}
