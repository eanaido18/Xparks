import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';

@immutable
class GuestMigrationReport extends Equatable {
  final List<String> droppedWatchlistSymbols;
  final List<String> workspacesKeptInBackup;
  final bool guestPaperDataArchived;

  const GuestMigrationReport({
    this.droppedWatchlistSymbols = const [],
    this.workspacesKeptInBackup = const [],
    this.guestPaperDataArchived = false,
  });

  @override
  List<Object?> get props => [
        droppedWatchlistSymbols,
        workspacesKeptInBackup,
        guestPaperDataArchived,
      ];
}
