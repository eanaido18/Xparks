import 'package:dio/dio.dart';

/// Factory for configured Dio HTTP client.
abstract final class DioClientFactory {
  static Dio create({
    String? baseUrl,
    Map<String, dynamic>? headers,
  }) {
    return Dio(
      BaseOptions(
        baseUrl: baseUrl ?? '',
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        sendTimeout: const Duration(seconds: 10),
        headers: headers,
      ),
    );
  }
}
