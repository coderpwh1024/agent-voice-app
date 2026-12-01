import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../config/app_config.dart';
import 'api_models.dart';
import 'chat_record_models.dart';
import 'execution_models.dart';
import 'layered_memory_models.dart';

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => statusCode == 0 ? message : 'HTTP $statusCode: $message';
}

class AgentApiClient {
  AgentApiClient(this.config, {HttpClient? httpClient})
    : _httpClient = httpClient ?? HttpClient() {
    _httpClient.connectionTimeout = const Duration(seconds: 10);
  }

  final AppConfig config;
  final HttpClient _httpClient;

  Uri uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse(config.baseUrl.trim());
    final normalizedPath =
        '${base.path.replaceAll(RegExp(r'/$'), '')}/'
        '${path.replaceFirst(RegExp(r'^/'), '')}';
    return base.replace(path: normalizedPath, queryParameters: query);
  }

  Future<EmailCodeAccepted> requestEmailCode(String email) async {
    return EmailCodeAccepted.fromJson(
      await _request(
        'POST',
        '/auth/email/code',
        body: <String, Object?>{'email': email.trim().toLowerCase()},
        authenticated: false,
      ),
    );
  }

  Future<EmailAuthResult> verifyEmailCode({
    required String email,
    required String code,
  }) async {
    return EmailAuthResult.fromJson(
      await _request(
        'POST',
        '/auth/email/verify',
        body: <String, Object?>{
          'email': email.trim().toLowerCase(),
          'code': code.trim(),
        },
        authenticated: false,
      ),
    );
  }

  Future<VoiceCapabilities> capabilities() async {
    return VoiceCapabilities.fromJson(
      await _request('GET', '/voice/capabilities'),
    );
  }

  Future<AuthUser> currentUser() async {
    return AuthUser.fromJson(await _request('GET', '/users/me'));
  }

  Future<AuthUser> updateCurrentUser({
    String? nickname,
    Uint8List? imageBytes,
    String? imageName,
    String? imageContentType,
  }) async {
    if (nickname == null && imageBytes == null) {
      throw const ApiException(0, '昵称或头像至少需要修改一项');
    }

    final boundary =
        '----AgentVoice${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
    final multipart = BytesBuilder(copy: false);

    void addText(String value) => multipart.add(utf8.encode(value));

    if (nickname != null) {
      addText('--$boundary\r\n');
      addText('Content-Disposition: form-data; name="nickname"\r\n\r\n');
      addText('$nickname\r\n');
    }
    if (imageBytes != null) {
      final safeName = (imageName ?? 'avatar.jpg').replaceAll(
        RegExp(r'[\r\n"]'),
        '_',
      );
      addText('--$boundary\r\n');
      addText(
        'Content-Disposition: form-data; name="image"; '
        'filename="$safeName"\r\n',
      );
      addText(
        'Content-Type: ${imageContentType ?? 'application/octet-stream'}\r\n\r\n',
      );
      multipart.add(imageBytes);
      addText('\r\n');
    }
    addText('--$boundary--\r\n');
    final payload = multipart.takeBytes();

    try {
      final request = await _httpClient.openUrl('PATCH', uri('/users/me'));
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${config.accessToken.trim()}',
      );
      request.headers.contentType = ContentType(
        'multipart',
        'form-data',
        parameters: <String, String>{'boundary': boundary},
      );
      request.contentLength = payload.length;
      request.add(payload);
      return AuthUser.fromJson(await _decodeResponse(await request.close()));
    } on ApiException {
      rethrow;
    } on SocketException catch (error) {
      throw ApiException(0, '无法连接后端：${error.message}');
    } on HandshakeException catch (error) {
      throw ApiException(0, 'TLS 握手失败：${error.message}');
    }
  }

  /// Uploads one file once; callers decide whether an uncertain upload is retried.
  Future<Map<String, dynamic>> uploadFileJson({
    required Uint8List bytes,
    required String name,
    required String contentType,
  }) async {
    if (config.accessToken.trim().isEmpty) {
      throw const ApiException(401, '请先登录');
    }
    final safeName = name.replaceAll('\\', '/').split('/').last.trim();
    if (safeName.isEmpty ||
        safeName.runes.length > 255 ||
        safeName.runes.any((r) => r < 32 || r == 127) ||
        !RegExp(r'^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$')
            .hasMatch(contentType)) {
      throw const ApiException(422, '文件名称或格式无效');
    }
    if (bytes.isEmpty) throw const ApiException(422, '不能上传空文件');
    final boundary =
        '----AgentFile${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
    final encodedName = safeName.replaceAll('"', '%22');
    final header = utf8.encode(
      '--$boundary\r\nContent-Disposition: form-data; name="file"; filename="$encodedName"\r\nContent-Type: $contentType\r\n\r\n',
    );
    final footer = utf8.encode('\r\n--$boundary--\r\n');
    HttpClientRequest? activeRequest;
    var expired = false;
    try {
      return await (() async {
        final request = await _httpClient.openUrl('POST', uri('/files'));
        activeRequest = request;
        if (expired) {
          request.abort();
          throw const ApiException(504, '上传超时');
        }
        request.followRedirects = false;
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${config.accessToken.trim()}',
        );
        request.headers.contentType = ContentType(
          'multipart',
          'form-data',
          parameters: {'boundary': boundary},
        );
        request.contentLength = header.length + bytes.length + footer.length;
        request.add(header);
        await request.addStream(Stream<List<int>>.value(bytes));
        request.add(footer);
        return _decodeResponse(await request.close());
      })().timeout(
        const Duration(seconds: 150),
        onTimeout: () {
          expired = true;
          activeRequest?.abort();
          throw const ApiException(504, '上传结果未确认，请重新上传或更换图片');
        },
      );
    } on SocketException {
      throw const ApiException(0, '上传连接中断，请检查网络后重试');
    } on HandshakeException {
      throw const ApiException(0, '无法建立安全的上传连接');
    } on FormatException {
      throw const ApiException(502, '上传结果无法确认，请稍后再试');
    }
  }

  Future<VoiceSession> createVoiceSession({
    required String agentId,
    required String voice,
    String? threadId,
    String activation = 'tap',
    String inputMode = 'conversation',
    String? memoryMode,
    String? wakeWord,
    String? wakeEngine,
    int? preRollSamples,
  }) async {
    final body = <String, Object?>{
      'agent_id': agentId,
      'voice': voice,
      'language': 'zh',
      'turn_detection': inputMode == 'transcription' ? 'manual' : 'server_vad',
      'activation': activation,
    };
    if (inputMode != 'conversation') body['input_mode'] = inputMode;
    if (memoryMode != null) body['memory_mode'] = memoryMode;
    if (threadId != null) {
      body['thread_id'] = threadId;
    }
    if (activation == 'wake_word') {
      body['wake_word'] = wakeWord;
      body['wake_engine'] = wakeEngine;
      body['pre_roll_samples'] = preRollSamples ?? 0;
    }
    return VoiceSession.fromJson(
      await _request('POST', '/voice/sessions', body: body),
    );
  }

  Future<void> closeVoiceSession(String sessionId) async {
    await _request('DELETE', '/voice/sessions/$sessionId');
  }

  Map<String, String>? _layeredMemoryQuery([Map<String, String>? extra]) {
    final userId = config.userId.trim();
    final params = <String, String>{
      if (userId.isNotEmpty) 'user_id': userId,
      ...?extra,
    };
    return params.isEmpty ? null : params;
  }

  String _requireLayeredMemoryId(String id) {
    final normalized = id.trim();
    if (normalized.isEmpty) {
      throw const ApiException(422, '记忆编号不能为空');
    }
    return Uri.encodeComponent(normalized);
  }

  Future<LayeredMemorySummary> layeredMemorySummary() async {
    final json = await _request(
      'GET',
      '/layered-memories/summary',
      query: _layeredMemoryQuery(),
    ).timeout(const Duration(seconds: 20));
    return LayeredMemorySummary.fromJson(json);
  }

  Future<LayeredMemoryListResult> listLayeredMemories({
    String? layer,
    String? category,
    String? scope,
    String? query,
    bool? enabled,
    bool includeInactive = false,
    int limit = 100,
  }) async {
    final params = <String, String>{
      if (layer != null && layer.trim().isNotEmpty) 'layer': layer.trim(),
      if (category != null && category.trim().isNotEmpty)
        'category': category.trim(),
      if (scope != null && scope.trim().isNotEmpty) 'scope': scope.trim(),
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
      if (enabled != null) 'enabled': enabled ? 'true' : 'false',
      if (includeInactive) 'include_inactive': 'true',
      'limit': limit.clamp(1, 200).toString(),
    };
    final json = await _request(
      'GET',
      '/layered-memories',
      query: _layeredMemoryQuery(params),
    ).timeout(const Duration(seconds: 20));
    return LayeredMemoryListResult.fromJson(json);
  }

  Future<LayeredMemoryItem> getLayeredMemory(String id) async {
    final encodedId = _requireLayeredMemoryId(id);
    final json = await _request(
      'GET',
      '/layered-memories/$encodedId',
      query: _layeredMemoryQuery(),
    ).timeout(const Duration(seconds: 20));
    return LayeredMemoryItem.fromJson(json);
  }

  Future<LayeredMemoryItem> createLayeredMemory(
    LayeredMemoryDraft draft,
  ) async {
    final json = await _request(
      'POST',
      '/layered-memories',
      query: _layeredMemoryQuery(),
      body: draft.toJson(),
    ).timeout(const Duration(seconds: 20));
    return LayeredMemoryItem.fromJson(json);
  }

  Future<LayeredMemoryItem> updateLayeredMemory(
    String id,
    LayeredMemoryPatch patch,
  ) async {
    final encodedId = _requireLayeredMemoryId(id);
    final json = await _request(
      'PATCH',
      '/layered-memories/$encodedId',
      query: _layeredMemoryQuery(),
      body: patch.toJson(),
    ).timeout(const Duration(seconds: 20));
    return LayeredMemoryItem.fromJson(json);
  }

  Future<int> deleteLayeredMemory(String id) async {
    final encodedId = _requireLayeredMemoryId(id);
    final json = await _request(
      'DELETE',
      '/layered-memories/$encodedId',
      query: _layeredMemoryQuery(),
    ).timeout(const Duration(seconds: 20));
    return (json['deleted_count'] as num?)?.toInt() ?? 0;
  }

  Future<int> deleteAllLayeredMemories() async {
    final json = await _request(
      'DELETE',
      '/layered-memories',
      query: _layeredMemoryQuery(),
    ).timeout(const Duration(seconds: 20));
    return (json['deleted_count'] as num?)?.toInt() ?? 0;
  }

  Future<LayeredMemoryLineage> layeredMemoryLineage(String id) async {
    final encodedId = _requireLayeredMemoryId(id);
    final json = await _request(
      'GET',
      '/layered-memories/$encodedId/lineage',
      query: _layeredMemoryQuery(),
    ).timeout(const Duration(seconds: 20));
    return LayeredMemoryLineage.fromJson(json);
  }

  Future<Map<String, dynamic>> triggerLayeredMemoryReflection(
    String threadId,
  ) async {
    final normalizedThreadId = threadId.trim();
    if (normalizedThreadId.isEmpty) {
      throw const ApiException(422, '对话编号不能为空');
    }
    return _request(
      'POST',
      '/layered-memories/reflect',
      query: _layeredMemoryQuery(),
      body: <String, Object?>{'thread_id': normalizedThreadId},
    ).timeout(const Duration(seconds: 60));
  }

  Future<List<ThreadSummary>> threads(String agentId) async {
    if (config.userId.trim().isEmpty) {
      throw const ApiException(0, '查看历史需要在设置中填写 user_id');
    }
    final json = await _request(
      'GET',
      '/$agentId/threads',
      query: <String, String>{'user_id': config.userId.trim(), 'limit': '50'},
    );
    return (json['threads'] as List<dynamic>? ?? const [])
        .map((item) => ThreadSummary.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<ChatItem>> history(String agentId, String threadId) async {
    final json = await _request(
      'POST',
      '/$agentId/history',
      body: <String, Object?>{'thread_id': threadId},
    );
    return (json['messages'] as List<dynamic>? ?? const [])
        .map((item) => ChatItem.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<ExecutionSnapshot>> executions(
    String agentId,
    String threadId,
  ) async {
    final json = await _request(
      'GET',
      '/${Uri.encodeComponent(agentId)}/executions',
      query: {
        'thread_id': threadId,
        if (config.userId.trim().isNotEmpty) 'user_id': config.userId.trim(),
      },
    ).timeout(const Duration(seconds: 20));
    final rows = json['executions'];
    if (rows is! List) throw const ApiException(502, '执行状态格式无效');
    return rows
        .map(ExecutionSnapshot.tryParse)
        .whereType<ExecutionSnapshot>()
        .toList();
  }

  Future<List<ChatRecordDay>> chatRecords(String agentId) async {
    final json = await _request(
      'GET',
      '/${Uri.encodeComponent(agentId)}/chat-records',
      query: _chatRecordQuery(),
    );
    final records = (json['records'] as List<dynamic>? ?? const [])
        .map((item) => ChatRecordDay.fromJson(item as Map<String, dynamic>))
        .toList();
    records.sort((a, b) => b.latestAt.compareTo(a.latestAt));
    return records;
  }

  Future<ChatRecordDetail> chatRecordDetail(
    String agentId,
    String recordDate,
  ) async {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(recordDate)) {
      throw const ApiException(0, '请选择有效的聊天记录日期');
    }
    final json = await _request(
      'GET',
      '/${Uri.encodeComponent(agentId)}/chat-records/$recordDate',
      query: _chatRecordQuery(),
    );
    return ChatRecordDetail.fromJson(json);
  }

  Map<String, String> _chatRecordQuery() {
    final userId = config.userId.trim();
    if (userId.isEmpty) {
      throw const ApiException(0, '请先登录后查看聊天记录');
    }
    return <String, String>{'user_id': userId};
  }

  Uri websocketUri(String sessionId) {
    final httpUri = uri('/voice/sessions/$sessionId/ws');
    return httpUri.replace(scheme: httpUri.scheme == 'https' ? 'wss' : 'ws');
  }

  Map<String, dynamic> websocketHeaders() => <String, dynamic>{
    HttpHeaders.authorizationHeader: 'Bearer ${config.accessToken.trim()}',
  };

  Future<Map<String, dynamic>> requestJson(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    Map<String, String> headers = const {},
  }) => _request(method, path, query: query, body: body, headers: headers);

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    bool authenticated = true,
    Map<String, String> headers = const {},
  }) async {
    try {
      final request = await _httpClient.openUrl(method, uri(path, query));
      if (authenticated) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${config.accessToken.trim()}',
        );
      }
      headers.forEach((name, value) => request.headers.set(name, value));
      request.headers.contentType = ContentType.json;
      if (body != null) {
        request.write(jsonEncode(body));
      }
      return await _decodeResponse(await request.close());
    } on ApiException {
      rethrow;
    } on SocketException catch (error) {
      throw ApiException(0, '无法连接后端：${error.message}');
    } on HandshakeException catch (error) {
      throw ApiException(0, 'TLS 握手失败：${error.message}');
    }
  }

  Future<Map<String, dynamic>> _decodeResponse(
    HttpClientResponse response,
  ) async {
    final text = await utf8.decoder.bind(response).join();
    final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = _errorMessage(decoded, text);
      throw ApiException(response.statusCode, detail);
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object');
    }
    if (decoded.containsKey('code') && decoded.containsKey('data')) {
      final code = decoded['code'];
      if (code != 200) {
        throw ApiException(
          response.statusCode,
          decoded['message']?.toString() ?? '请求失败',
        );
      }
      final data = decoded['data'];
      if (data == null) {
        return <String, dynamic>{};
      }
      if (data is! Map<String, dynamic>) {
        throw const FormatException('Expected response data to be an object');
      }
      return data;
    }
    return decoded;
  }

  String _errorMessage(Object? decoded, String fallback) {
    if (decoded is! Map<String, dynamic>) {
      return fallback.isEmpty ? '请求失败' : fallback;
    }
    final detail = decoded['detail'];
    if (detail is String && detail.isNotEmpty) {
      return detail;
    }
    if (detail is List && detail.isNotEmpty) {
      final first = detail.first;
      if (first is Map<String, dynamic>) {
        return first['msg']?.toString() ?? '请求参数不正确';
      }
    }
    return decoded['message']?.toString() ??
        (fallback.isEmpty ? '请求失败' : fallback);
  }

  void close() => _httpClient.close(force: true);
}
