import 'dart:async';

import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/quota_limits.dart';
import 'failures.dart';

/// Maps infrastructure exceptions (Postgres, HTTP, Supabase Auth, network) into [Failure].
abstract final class ErrorMapper {
  static Failure mapException(Object error) {
    if (error is Failure) return error;
    if (error is AuthException) {
      return AuthFailure(error.message);
    }
    if (error is PostgrestException) {
      return mapPostgrest(error);
    }
    if (error is DioException) {
      return mapDio(error);
    }
    if (error is TimeoutException) {
      return NetworkFailure(error.message ?? 'Request timed out');
    }
    if (error is http.ClientException) {
      return NetworkFailure(error.message);
    }
    // Web-safe SocketException / HandshakeException detection without importing dart:io.
    final typeName = error.runtimeType.toString();
    if (typeName.contains('SocketException') ||
        typeName.contains('HandshakeException') ||
        typeName.contains('WebSocket')) {
      return NetworkFailure(error.toString());
    }
    return UnknownFailure(error.toString());
  }

  static Failure mapPostgrest(PostgrestException error) {
    final code = error.code ?? '';
    final msg = error.message;

    if (code == 'P0001') {
      if (msg.contains('QUOTA_WATCHLIST')) {
        return const QuotaExceededFailure(
          QuotaLimits.maxWatchlistFreeTier,
          'Watchlist limit reached (max 30 symbols on Free Tier)',
        );
      }
      if (msg.contains('QUOTA_ALERTS')) {
        return const QuotaExceededFailure(
          QuotaLimits.maxActiveAlertsFreeTier,
          'Active alerts limit reached (max 20 on Free Tier)',
        );
      }
      if (msg.contains('QUOTA_')) {
        return QuotaExceededFailure(0, msg);
      }
      if (msg.contains('INSUFFICIENT_FUNDS')) {
        return InsufficientFundsFailure(msg);
      }
      if (msg.contains('INSUFFICIENT_POSITION')) {
        return InsufficientPositionFailure(msg);
      }
      if (msg.contains('VERSION_CONFLICT')) {
        return VersionConflictFailure(msg);
      }
      if (msg.contains('INVALID_')) {
        return ValidationFailure(msg);
      }
    }

    if (code == '23514') {
      return ValidationFailure(msg);
    }
    if (code == '42501' || code == 'PGRST301') {
      return AuthFailure(msg);
    }

    return UnknownFailure(msg);
  }

  static Failure mapDio(DioException error) {
    final status = error.response?.statusCode;
    final data = error.response?.data;
    final bodyMsg = data is Map<String, dynamic> ? data['error']?.toString() : null;

    if (status == 429) {
      final retryAfter = data is Map<String, dynamic>
          ? int.tryParse(data['retryAfterSec']?.toString() ?? '') ?? 60
          : 60;
      return RateLimitedFailure(retryAfter, bodyMsg ?? 'Rate limited');
    }
    if (status == 400) {
      return ValidationFailure(bodyMsg ?? 'Invalid request');
    }
    if (status == 401 || status == 403) {
      return AuthFailure(bodyMsg ?? 'Unauthorized');
    }
    return NetworkFailure(bodyMsg ?? error.message ?? 'Network error');
  }
}
