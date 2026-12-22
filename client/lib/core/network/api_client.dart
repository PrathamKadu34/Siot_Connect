import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../constants/app_strings.dart';
import '../errors/failures.dart';

/// HTTP client for the SIOT CONNECT REST API.
/// Sends Bearer JWT from an injected token provider; never persists passwords.
class ApiClient {
  ApiClient({String? baseUrl, http.Client? httpClient, this.tokenProvider})
      : baseUrl = baseUrl ?? AppStrings.apiBaseUrl,
        _client = httpClient ?? http.Client();

  final String baseUrl;
  final http.Client _client;
  final Future<String?> Function()? tokenProvider;
  static const Duration timeout = Duration(seconds: 15);

  Uri _uri(String path, [Map<String, String>? query]) {
    final clean = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$baseUrl$clean').replace(queryParameters: query);
  }

  Map<String, String> _headers() {
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
  }

  Future<Map<String, dynamic>> _authorizedHeaders() async {
    final headers = _headers();
    final token = await tokenProvider?.call();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Future<Map<String, dynamic>> get(String path, [Map<String, String>? query]) async {
    return _send(() => _client.get(_uri(path, query), headers: await _authorizedHeaders()).timeout(timeout));
  }

  Future<Map<String, dynamic>> post(String path, Object body) async {
    return _send(() => _client.post(
      _uri(path),
      headers: await _authorizedHeaders(),
      body: jsonEncode(body),
    ).timeout(timeout));
  }

  Future<Map<String, dynamic>> patch(String path, Object body) async {
    return _send(() => _client.patch(
      _uri(path),
      headers: await _authorizedHeaders(),
      body: jsonEncode(body),
    ).timeout(timeout));
  }

  Future<Map<String, dynamic>> delete(String path) async {
    return _send(() => _client.delete(
      _uri(path),
      headers: await _authorizedHeaders(),
    ).timeout(timeout));
  }

  Future<Map<String, dynamic>> _send(Future<http.Response> Function() action) async {
    http.Response response;
    try {
      response = await action();
    } on SocketException {
      throw const OfflineFailure();
    } on http.ClientException catch (e) {
      throw OfflineFailure('Could not reach the server: ${e.message}');
    } on FormatException {
      throw const ServerFailure('Invalid server response');
    }

    Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw ServerFailure('Unexpected server response', statusCode: response.statusCode);
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = decoded['data'];
      if (data is Map<String, dynamic>) return data;
      return {'value': data};
    }

    final error = decoded['error'] as Map<String, dynamic>?;
    final code = error?['code'] as String?;
    final message = error?['message'] as String? ?? 'Request failed (${response.statusCode})';

    if (response.statusCode == 401) throw AuthFailure(message, code: code);
    if (response.statusCode == 403) throw PermissionFailure(message, code: code);
    if (response.statusCode == 400 || response.statusCode == 422) {
      throw ValidationFailure(message, code: code);
    }
    throw ServerFailure(message, code: code, statusCode: response.statusCode);
  }

  void dispose() => _client.close();
}
