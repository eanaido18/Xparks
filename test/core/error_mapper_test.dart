import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/core/errors/error_mapper.dart';
import 'package:xparks/core/errors/failures.dart';

void main() {
  group('ErrorMapper', () {
    test('maps TimeoutException, ClientException, and SocketException to NetworkFailure', () {
      expect(
        ErrorMapper.mapException(TimeoutException('timed out')),
        isA<NetworkFailure>(),
      );
      expect(
        ErrorMapper.mapException(http.ClientException('connection closed')),
        isA<NetworkFailure>(),
      );
      expect(
        ErrorMapper.mapException(const SocketException('Failed host lookup')),
        isA<NetworkFailure>(),
      );
    });

    test('maps Postgres P0001 domain error prefixes accurately', () {
      expect(
        ErrorMapper.mapException(
          const PostgrestException(message: 'QUOTA_WATCHLIST: max 30', code: 'P0001'),
        ),
        isA<QuotaExceededFailure>().having((f) => f.limit, 'limit', 30),
      );
      expect(
        ErrorMapper.mapException(
          const PostgrestException(message: 'QUOTA_ALERTS: max 20', code: 'P0001'),
        ),
        isA<QuotaExceededFailure>().having((f) => f.limit, 'limit', 20),
      );
      expect(
        ErrorMapper.mapException(
          const PostgrestException(message: 'INSUFFICIENT_FUNDS', code: 'P0001'),
        ),
        isA<InsufficientFundsFailure>(),
      );
      expect(
        ErrorMapper.mapException(
          const PostgrestException(message: 'INSUFFICIENT_POSITION', code: 'P0001'),
        ),
        isA<InsufficientPositionFailure>(),
      );
      expect(
        ErrorMapper.mapException(
          const PostgrestException(message: 'VERSION_CONFLICT', code: 'P0001'),
        ),
        isA<VersionConflictFailure>(),
      );
      expect(
        ErrorMapper.mapException(
          const PostgrestException(message: 'INVALID_PRICE', code: 'P0001'),
        ),
        isA<ValidationFailure>(),
      );
    });

    test('maps HTTP 429 DioException with retryAfterSec to RateLimitedFailure', () {
      final err = DioException(
        requestOptions: RequestOptions(path: '/market-proxy'),
        response: Response(
          requestOptions: RequestOptions(path: '/market-proxy'),
          statusCode: 429,
          data: {'error': 'Upstream rate limit exceeded', 'retryAfterSec': 45},
        ),
        type: DioExceptionType.badResponse,
      );

      expect(
        ErrorMapper.mapException(err),
        isA<RateLimitedFailure>().having((f) => f.retryAfterSec, 'retryAfterSec', 45),
      );
    });
  });
}
