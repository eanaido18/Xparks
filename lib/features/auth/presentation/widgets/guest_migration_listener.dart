import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/auth/domain/entities/guest_migration_report.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';

/// Keeps [guestMigrationProvider] alive and reports its outcome in a SnackBar.
/// Mount once above the app shell (CP-3 integration in `app.dart`/router).
class GuestMigrationListener extends ConsumerWidget {
  const GuestMigrationListener({super.key, required this.child});

  final Widget child;

  static String? describe(GuestMigrationReport report) {
    final parts = <String>[
      if (report.droppedWatchlistSymbols.isNotEmpty)
        'Watchlist is full (30). Not added: ${report.droppedWatchlistSymbols.join(', ')}.',
      if (report.workspacesKeptInBackup.isNotEmpty)
        'Chart drawings for ${report.workspacesKeptInBackup.join(', ')} were too large to merge and were kept on this device.',
      if (report.guestPaperDataArchived)
        'Guest paper trades were archived on this device. Your cloud portfolio is used from now on.',
    ];
    return parts.isEmpty ? null : parts.join('\n');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(guestMigrationProvider, (previous, next) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      switch (next) {
        case AsyncData(:final value?):
          final message = describe(value);
          if (message != null) {
            messenger.showSnackBar(SnackBar(content: Text(message)));
          }
        case AsyncError(:final error):
          final message = error is Failure ? error.message : 'Unexpected error';
          messenger.showSnackBar(
            SnackBar(content: Text('Could not sync guest data: $message')),
          );
        default:
          break;
      }
    });
    return child;
  }
}
