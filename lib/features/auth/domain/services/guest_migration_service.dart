import '../entities/auth_user.dart';
import '../entities/guest_migration_report.dart';

/// Orchestrates one-time Guest -> Cloud migration after a session is established.
/// Idempotent: guarded by Hive key `migratedForUserId`.
abstract interface class GuestMigrationService {
  Future<GuestMigrationReport> migrateIfNeeded(AuthUser user);
}
