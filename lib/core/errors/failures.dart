import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';

/// Pure Dart failure hierarchy shared across domain, data, and presentation.
@immutable
sealed class Failure extends Equatable {
  final String message;
  const Failure(this.message);

  @override
  List<Object?> get props => [message];
}

final class NetworkFailure extends Failure {
  const NetworkFailure([super.message = 'Network error']);
}

final class RateLimitedFailure extends Failure {
  final int retryAfterSec;
  const RateLimitedFailure(this.retryAfterSec, [super.message = 'Rate limited']);

  @override
  List<Object?> get props => [retryAfterSec, message];
}

final class QuotaExceededFailure extends Failure {
  final int limit;
  const QuotaExceededFailure(this.limit, [super.message = 'Free tier limit reached']);

  @override
  List<Object?> get props => [limit, message];
}

final class InsufficientFundsFailure extends Failure {
  const InsufficientFundsFailure([super.message = 'Insufficient virtual cash']);
}

final class InsufficientPositionFailure extends Failure {
  const InsufficientPositionFailure([super.message = 'Insufficient position']);
}

final class VersionConflictFailure extends Failure {
  const VersionConflictFailure([super.message = 'Workspace changed on another device']);
}

final class AuthFailure extends Failure {
  const AuthFailure([super.message = 'Authentication failed']);
}

final class ValidationFailure extends Failure {
  const ValidationFailure([super.message = 'Invalid input']);
}

final class UnknownFailure extends Failure {
  const UnknownFailure([super.message = 'Unexpected error']);
}
