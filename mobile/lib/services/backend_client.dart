import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class BackendStatus {
  const BackendStatus({
    required this.reachable,
    required this.mode,
    this.freellmapiReachable = false,
    this.freellmapiConfigured = false,
    this.freellmapiLiveEnabled = false,
    this.freellmapiModel = '',
    this.freellmapiModelAvailable = false,
    this.freellmapiFallbackModel = '',
    this.freellmapiEmbeddingModels = const [],
    this.freellmapiAvailableCount = 0,
    this.freellmapiError,
    required this.sarvamConfigured,
    required this.liveSarvamEnabled,
    this.budget,
    this.errorMessage,
  });

  final bool reachable;
  final String mode; // local | freellmapi | sarvam
  final bool freellmapiReachable;
  final bool freellmapiConfigured;
  final bool freellmapiLiveEnabled;
  final String freellmapiModel;
  final bool freellmapiModelAvailable;
  final String freellmapiFallbackModel;
  final List<String> freellmapiEmbeddingModels;
  final int freellmapiAvailableCount;
  final String? freellmapiError;
  final bool sarvamConfigured;
  final bool liveSarvamEnabled;
  final Map<String, dynamic>? budget;
  final String? errorMessage;

  bool get freellmapiReady =>
      reachable && freellmapiReachable && freellmapiLiveEnabled;

  String get displayModeLabel {
    if (!reachable) {
      return 'LOCAL';
    }
    if (mode == 'freellmapi') {
      return freellmapiReady ? 'FREELLMAPI' : 'FREELLMAPI (OFFLINE)';
    }
    if (mode == 'sarvam') {
      return liveSarvamEnabled ? 'SARVAM' : 'SARVAM (DISABLED)';
    }
    return 'LOCAL';
  }

  static const offline = BackendStatus(
    reachable: false,
    mode: 'local',
    sarvamConfigured: false,
    liveSarvamEnabled: false,
  );
}

class BackendException implements Exception {
  const BackendException(this.message, {this.statusCode, this.errorCode});
  final String message;
  final int? statusCode;
  final String? errorCode;

  @override
  String toString() => message;
}

/// Thin HTTP client for the FastAPI gateway. NEVER holds API keys.
class BackendClient {
  BackendClient({required this.baseUrl, http.Client? httpClient})
    : _client = httpClient ?? http.Client();

  final String baseUrl;
  final http.Client _client;

  Uri _uri(String path) =>
      Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}$path');

  Future<BackendStatus> fetchHealth() async {
    try {
      final resp = await _client
          .get(_uri('/health'))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) {
        return BackendStatus(
          reachable: false,
          mode: 'local',
          sarvamConfigured: false,
          liveSarvamEnabled: false,
          errorMessage: 'Backend returned HTTP ${resp.statusCode}',
        );
      }
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final free = body['freellmapi'] as Map<String, dynamic>? ?? const {};
      return BackendStatus(
        reachable: true,
        mode: body['mode']?.toString() ?? 'local',
        freellmapiReachable: free['reachable'] as bool? ?? false,
        freellmapiConfigured: free['configured'] as bool? ?? false,
        freellmapiLiveEnabled:
            body['freellmapi_live_enabled'] as bool? ??
            free['live_enabled'] as bool? ??
            false,
        freellmapiModel: free['configured_model']?.toString() ?? '',
        freellmapiModelAvailable:
            free['configured_model_available'] as bool? ?? false,
        freellmapiFallbackModel: free['fallback_model']?.toString() ?? '',
        freellmapiEmbeddingModels:
            (free['embedding_models'] as List<dynamic>? ?? const [])
                .cast<String>(),
        freellmapiAvailableCount:
            (free['available_model_count'] as num?)?.toInt() ?? 0,
        freellmapiError: free['error']?.toString(),
        sarvamConfigured: body['sarvam_configured'] as bool? ?? false,
        liveSarvamEnabled: body['live_sarvam_enabled'] as bool? ?? false,
        budget: body['budget'] as Map<String, dynamic>?,
      );
    } catch (_) {
      return const BackendStatus(
        reachable: false,
        mode: 'local',
        sarvamConfigured: false,
        liveSarvamEnabled: false,
        errorMessage:
            'Backend unreachable — start FastAPI on port 8000 for AI.',
      );
    }
  }

  Future<Map<String, dynamic>> fetchUsage() async {
    final resp = await _client
        .get(_uri('/v1/usage'))
        .timeout(const Duration(seconds: 6));
    if (resp.statusCode != 200) {
      throw BackendException(
        'Failed to fetch usage (${resp.statusCode}).',
        statusCode: resp.statusCode,
      );
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> setPaused(bool paused) async {
    final resp = await _client
        .post(_uri('/v1/usage/pause?paused=$paused'))
        .timeout(const Duration(seconds: 6));
    if (resp.statusCode != 200) {
      throw const BackendException('Failed to update pause state.');
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> reconcileBudget(
    double dashboardSpentInr,
    String notes,
  ) async {
    final resp = await _client
        .post(
          _uri('/v1/usage/reconcile'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'dashboard_spent_inr': dashboardSpentInr,
            'notes': notes,
          }),
        )
        .timeout(const Duration(seconds: 6));
    if (resp.statusCode != 200) {
      throw const BackendException('Reconciliation failed.');
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> plan(Map<String, dynamic> payload) async {
    try {
      final resp = await _client
          .post(
            _uri('/v1/plan'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 95));
      if (resp.statusCode != 200) {
        final (msg, code) = _extractDetail(resp);
        throw BackendException(
          msg,
          statusCode: resp.statusCode,
          errorCode: code,
        );
      }
      return jsonDecode(resp.body) as Map<String, dynamic>;
    } on BackendException {
      rethrow;
    } catch (e) {
      throw BackendException(
        'AI request failed ($e). Check that the backend and FreeLLMAPI are running.',
        errorCode: 'network_error',
      );
    }
  }

  Future<Map<String, dynamic>> comment(Map<String, dynamic> payload) async {
    try {
      final resp = await _client
          .post(
            _uri('/v1/comment'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 95));
      if (resp.statusCode != 200) {
        final (msg, code) = _extractDetail(resp);
        throw BackendException(
          msg,
          statusCode: resp.statusCode,
          errorCode: code,
        );
      }
      return jsonDecode(resp.body) as Map<String, dynamic>;
    } on BackendException {
      rethrow;
    } catch (e) {
      throw BackendException(
        'Comment AI request failed ($e).',
        errorCode: 'network_error',
      );
    }
  }

  Future<Map<String, dynamic>> estimateDocument({
    required Uint8List bytes,
    required String filename,
    String selectedPages = '',
  }) async {
    final req = http.MultipartRequest('POST', _uri('/v1/documents/estimate'))
      ..fields['selected_pages'] = selectedPages
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: filename),
      );
    final streamed = await _client
        .send(req)
        .timeout(const Duration(seconds: 20));
    final resp = await http.Response.fromStream(streamed);
    if (resp.statusCode != 200) {
      final (msg, code) = _extractDetail(resp);
      throw BackendException(msg, statusCode: resp.statusCode, errorCode: code);
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> parseDocument({
    required Uint8List bytes,
    required String filename,
    String selectedPages = '',
    String language = 'en-IN',
    bool allowPaidAi = false,
  }) async {
    final req = http.MultipartRequest('POST', _uri('/v1/documents/parse'))
      ..fields['selected_pages'] = selectedPages
      ..fields['language'] = language
      ..fields['allow_paid_ai'] = allowPaidAi.toString()
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: filename),
      );
    final streamed = await _client
        .send(req)
        .timeout(const Duration(seconds: 90));
    final resp = await http.Response.fromStream(streamed);
    if (resp.statusCode != 200) {
      final (msg, code) = _extractDetail(resp);
      throw BackendException(msg, statusCode: resp.statusCode, errorCode: code);
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  (String, String?) _extractDetail(http.Response resp) {
    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map && decoded['detail'] != null) {
        final detail = decoded['detail'];
        if (detail is Map) {
          return (
            detail['message']?.toString() ?? detail.toString(),
            detail['error_code']?.toString(),
          );
        }
        return (detail.toString(), null);
      }
    } catch (_) {}
    return ('Request failed (HTTP ${resp.statusCode}).', null);
  }
}
