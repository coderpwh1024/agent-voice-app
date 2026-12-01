import 'dart:convert';
import 'dart:io';

import 'package:agent_voice_app/core/api/api_client.dart';
import 'package:agent_voice_app/core/api/layered_memory_models.dart';
import 'package:agent_voice_app/core/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _sampleItemJson({
  String id = '11111111-1111-4111-8111-111111111111',
  String layer = 'core_profile',
  String category = 'profile',
  String scope = 'global',
  String text = '称呼我为阿文',
  String? procedureKey,
  String? procedureDomain,
  bool enabled = true,
  bool requiresConfirmation = false,
  String? validTo,
  String? supersededBy,
  int revision = 1,
  bool isDeleted = false,
}) => <String, Object?>{
  'id': id,
  'user_id': '42',
  'layer': layer,
  'category': category,
  'scope': scope,
  'text': text,
  'evidence': '以后叫我阿文',
  'subject': layer == 'semantic_entity' ? '语音助手' : null,
  'aliases': layer == 'semantic_entity' ? <String>['小美'] : <String>[],
  'fact_key': layer == 'core_profile' ? 'preferred_name' : null,
  'topic': layer == 'episodic' ? 'project' : null,
  'procedure_key': procedureKey,
  'procedure_domain': procedureDomain,
  'enabled': enabled,
  'requires_confirmation': requiresConfirmation,
  'attribution': 'user_explicit',
  'confidence': 0.95,
  'reinforcement_count': 2,
  'intent_status': 'active',
  'task_ref': 'task-1',
  'source_thread_id': 'thread-9',
  'source_turn_id': 'turn-3',
  'event_at': '2026-10-01T12:00:00Z',
  'valid_from': '2026-10-01T12:00:00Z',
  'valid_to': validTo,
  'superseded_by': supersededBy,
  'ingested_at': '2026-10-01T12:00:01Z',
  'updated_at': '2026-10-02T08:30:00Z',
  'revision': revision,
  'is_deleted': isDeleted,
};

void main() {
  test('defines five ordered cloud layers and item status getters', () {
    expect(LayeredMemoryLayer.orderedKeys, <String>[
      'core_profile',
      'semantic_entity',
      'episodic',
      'procedural',
      'digest',
    ]);
    expect(
      LayeredMemoryLayer.values.map((layer) => layer.code).toList(),
      <String>['L1', 'L2', 'L3', 'L4', 'L5'],
    );
    expect(
      LayeredMemoryLayer.fromKey('procedural')?.defaultCategory,
      'procedure',
    );
    expect(LayeredMemoryLayer.fromKey('unknown'), isNull);

    final activeProfile = LayeredMemoryItem.fromJson(_sampleItemJson());
    expect(activeProfile.isActive, isTrue);
    expect(activeProfile.isPendingProcedure, isFalse);
    expect(activeProfile.layerMeta, LayeredMemoryLayer.coreProfile);
    expect(activeProfile.reinforcementCount, 2);

    final pendingProc = LayeredMemoryItem.fromJson(
      _sampleItemJson(
        layer: 'procedural',
        category: 'procedure',
        procedureKey: 'image_review_first',
        procedureDomain: 'image',
        enabled: false,
        requiresConfirmation: true,
      ),
    );
    expect(pendingProc.isActive, isTrue);
    expect(pendingProc.isPendingProcedure, isTrue);

    final confirmedProc = LayeredMemoryItem.fromJson(
      _sampleItemJson(
        layer: 'procedural',
        category: 'procedure',
        procedureKey: 'image_review_first',
        procedureDomain: 'image',
        enabled: true,
        requiresConfirmation: false,
      ),
    );
    expect(confirmedProc.isPendingProcedure, isFalse);

    final superseded = LayeredMemoryItem.fromJson(
      _sampleItemJson(
        validTo: '2026-10-05T00:00:00Z',
        supersededBy: '22222222-2222-4222-8222-222222222222',
      ),
    );
    expect(superseded.isActive, isFalse);
    expect(superseded.isSuperseded, isTrue);

    final deleted = LayeredMemoryItem.fromJson(
      _sampleItemJson(isDeleted: true),
    );
    expect(deleted.isActive, isFalse);
  });

  test('serializes LayeredMemoryDraft and LayeredMemoryPatch cleanly', () {
    final draft = LayeredMemoryDraft(
      layer: 'semantic_entity',
      category: 'project',
      scope: '  work  ',
      text: '  语音服务端重构中  ',
      evidence: ' ',
      subject: ' agent-voice ',
      aliases: const <String>['AVS', '  ', '语音后端'],
      factKey: 'status',
      eventAt: DateTime.utc(2026, 10, 12, 9, 30),
    );
    final draftJson = draft.toJson();
    expect(draftJson['layer'], 'semantic_entity');
    expect(draftJson['category'], 'project');
    expect(draftJson['scope'], 'work');
    expect(draftJson['text'], '语音服务端重构中');
    expect(draftJson.containsKey('evidence'), isFalse);
    expect(draftJson['subject'], 'agent-voice');
    expect(draftJson['aliases'], <String>['AVS', '语音后端']);
    expect(draftJson['event_at'], '2026-10-12T09:30:00.000Z');
    expect(draftJson.containsKey('procedure_key'), isFalse);

    const emptyPatch = LayeredMemoryPatch();
    expect(emptyPatch.isEmpty, isTrue);

    const patch = LayeredMemoryPatch(
      text: ' 更新后的内容 ',
      enabled: true,
      requiresConfirmation: false,
      expectedRevision: 3,
    );
    expect(patch.isEmpty, isFalse);
    expect(patch.toJson(), <String, Object?>{
      'text': '更新后的内容',
      'enabled': true,
      'requires_confirmation': false,
      'expected_revision': 3,
    });
  });

  group('AgentApiClient cloud layered memory endpoints', () {
    late HttpServer server;
    late List<({String method, Uri uri, Object? body, String? auth})> recorded;

    setUp(() async {
      recorded = <({String method, Uri uri, Object? body, String? auth})>[];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    });

    tearDown(() async {
      await server.close(force: true);
    });

    AgentApiClient createClient({String userId = '42'}) => AgentApiClient(
      AppConfig(
        baseUrl: 'http://${server.address.host}:${server.port}',
        accessToken: 'jwt-token',
        userId: userId,
      ),
    );

    test('calls all nine layered memory endpoints with Bearer auth', () async {
      const id = '11111111-1111-4111-8111-111111111111';
      server.listen((request) async {
        final rawBody = await utf8.decoder.bind(request).join();
        final decodedBody = rawBody.isEmpty ? null : jsonDecode(rawBody);
        recorded.add((
          method: request.method,
          uri: request.uri,
          body: decodedBody,
          auth: request.headers.value(HttpHeaders.authorizationHeader),
        ));
        request.response.headers.contentType = ContentType.json;
        final Object data = switch ((request.method, request.uri.path)) {
          ('GET', '/layered-memories/summary') => <String, Object?>{
            'total_active': 7,
            'total_inactive': 2,
            'pending_procedures': 1,
            'layers': <Object?>[
              <String, Object?>{
                'layer': 'core_profile',
                'active_count': 3,
                'inactive_count': 1,
                'pending_confirmation_count': 0,
                'latest_updated_at': '2026-10-02T08:30:00Z',
              },
              <String, Object?>{
                'layer': 'procedural',
                'active_count': 2,
                'inactive_count': 0,
                'pending_confirmation_count': 1,
                'latest_updated_at': '2026-10-02T09:00:00Z',
              },
            ],
            'scopes': <String>['global', 'work'],
            'reflection_enabled': true,
            'archive_recall_enabled': true,
            'vector_enabled': false,
          },
          ('GET', '/layered-memories') => <String, Object?>{
            'items': <Object?>[_sampleItemJson()],
            'total': 1,
            'layer_counts': <String, int>{'core_profile': 1},
          },
          ('GET', '/layered-memories/$id') => _sampleItemJson(),
          ('POST', '/layered-memories') => _sampleItemJson(text: '新建记忆'),
          ('PATCH', '/layered-memories/$id') => _sampleItemJson(
            text: '更新记忆',
            revision: 2,
          ),
          ('GET', '/layered-memories/$id/lineage') => <String, Object?>{
            'current': _sampleItemJson(text: '更新记忆', revision: 2),
            'history': <Object?>[
              _sampleItemJson(
                id: '00000000-0000-4000-8000-000000000000',
                text: '旧记忆',
                validTo: '2026-10-02T00:00:00Z',
                supersededBy: id,
              ),
              _sampleItemJson(text: '更新记忆', revision: 2),
            ],
          },
          ('POST', '/layered-memories/reflect') => <String, Object?>{
            'status': 'completed',
            'promoted': 1,
            'superseded': 0,
            'episodes_added': 2,
            'procedures_proposed': 1,
            'digests_updated': 0,
            'duration_ms': 420,
          },
          ('DELETE', '/layered-memories/$id') => <String, Object?>{
            'deleted_count': 1,
          },
          ('DELETE', '/layered-memories') => <String, Object?>{
            'deleted_count': 5,
          },
          _ => throw StateError(
            'Unexpected route: ${request.method} ${request.uri.path}',
          ),
        };
        request.response.write(
          jsonEncode(<String, Object?>{
            'code': 200,
            'message': 'success',
            'data': data,
          }),
        );
        await request.response.close();
      });

      final api = createClient();
      addTearDown(api.close);

      final summary = await api.layeredMemorySummary();
      expect(summary.totalActive, 7);
      expect(summary.totalInactive, 2);
      expect(summary.pendingProcedures, 1);
      expect(summary.scopes, <String>['global', 'work']);
      expect(summary.reflectionEnabled, isTrue);
      expect(summary.archiveRecallEnabled, isTrue);
      expect(summary.vectorEnabled, isFalse);
      expect(summary.statForLayer('core_profile')?.activeCount, 3);
      expect(summary.statForLayer('procedural')?.pendingConfirmationCount, 1);

      final listed = await api.listLayeredMemories(
        layer: 'core_profile',
        category: 'profile',
        scope: 'global',
        query: '阿文',
        enabled: true,
        includeInactive: true,
        limit: 50,
      );
      expect(listed.total, 1);
      expect(listed.items.single.id, id);
      expect(listed.layerCounts['core_profile'], 1);

      final fetched = await api.getLayeredMemory(id);
      expect(fetched.id, id);

      final created = await api.createLayeredMemory(
        const LayeredMemoryDraft(
          layer: 'core_profile',
          category: 'profile',
          text: '新建记忆',
        ),
      );
      expect(created.text, '新建记忆');

      final updated = await api.updateLayeredMemory(
        id,
        const LayeredMemoryPatch(text: '更新记忆', expectedRevision: 1),
      );
      expect(updated.revision, 2);

      final lineage = await api.layeredMemoryLineage(id);
      expect(lineage.current.id, id);
      expect(lineage.history, hasLength(2));

      final reflected = await api.triggerLayeredMemoryReflection('thread-9');
      expect(reflected['status'], 'completed');
      expect(reflected['promoted'], 1);

      expect(await api.deleteLayeredMemory(id), 1);
      expect(await api.deleteAllLayeredMemories(), 5);

      expect(recorded, hasLength(9));
      expect(
        recorded.every((entry) => entry.auth == 'Bearer jwt-token'),
        isTrue,
      );
      expect(recorded[1].uri.queryParameters, <String, String>{
        'user_id': '42',
        'layer': 'core_profile',
        'category': 'profile',
        'scope': 'global',
        'q': '阿文',
        'enabled': 'true',
        'include_inactive': 'true',
        'limit': '50',
      });
      expect(recorded[6].body, <String, Object?>{'thread_id': 'thread-9'});
    });

    test('omits user_id query when config.userId is blank', () async {
      server.listen((request) async {
        recorded.add((
          method: request.method,
          uri: request.uri,
          body: null,
          auth: request.headers.value(HttpHeaders.authorizationHeader),
        ));
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode(<String, Object?>{
            'code': 200,
            'message': 'success',
            'data': <String, Object?>{'total_active': 0},
          }),
        );
        await request.response.close();
      });

      final api = createClient(userId: '  ');
      addTearDown(api.close);

      final summary = await api.layeredMemorySummary();
      expect(summary.totalActive, 0);
      expect(recorded.single.uri.hasQuery, isFalse);
    });
  });
}
