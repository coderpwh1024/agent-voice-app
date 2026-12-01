import 'dart:async';

import 'package:agent_voice_app/core/api/api_client.dart';
import 'package:agent_voice_app/core/api/layered_memory_models.dart';
import 'package:agent_voice_app/core/api/voice_protocol.dart';
import 'package:agent_voice_app/core/api/voice_socket.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/backend_auth.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('cloud five-layer memory CRUD and voice session recall', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox.shrink());
    final api = AgentApiClient(await backendTestConfig());
    addTearDown(api.close);

    final capabilities = await api.capabilities();
    expect(capabilities.layeredMemory.enabled, isTrue);

    final createdProfile = await api.createLayeredMemory(
      const LayeredMemoryDraft(
        layer: 'core_profile',
        category: 'profile',
        factKey: 'preferred_name',
        text: '希望以后称呼我为青竹七号',
        scope: 'personal',
      ),
    );
    addTearDown(() async {
      try {
        await api.deleteLayeredMemory(createdProfile.id);
      } catch (_) {}
    });

    final createdProcedure = await api.createLayeredMemory(
      const LayeredMemoryDraft(
        layer: 'procedural',
        category: 'procedure',
        procedureKey: 'image_review_first',
        procedureDomain: 'image',
        text: '以后生成图片前先给我看画面方案，不要直接生图。',
        enabled: true,
        requiresConfirmation: false,
      ),
    );
    addTearDown(() async {
      try {
        await api.deleteLayeredMemory(createdProcedure.id);
      } catch (_) {}
    });

    final listed = await api.listLayeredMemories(layer: 'core_profile');
    expect(listed.items.any((item) => item.id == createdProfile.id), isTrue);

    final session = await api.createVoiceSession(
      agentId: capabilities.defaultAgentId ?? capabilities.agents.first.id,
      voice: capabilities.defaultVoice ?? capabilities.voices.first,
      inputMode: 'text',
      memoryMode: 'cloud',
    );
    addTearDown(() => api.closeVoiceSession(session.sessionId));

    final socket = await VoiceSocket.connect(
      api.websocketUri(session.sessionId),
      headers: api.websocketHeaders(),
    );
    addTearDown(socket.close);

    final ready = Completer<void>();
    var done = Completer<Map<String, dynamic>>();
    var output = StringBuffer();
    final subscription = socket.messages
        .asyncMap((message) async {
          if (message is! VoiceSocketEventMessage) return;
          final event = message.event;
          switch (event['type']) {
            case 'session.ready':
              if (!ready.isCompleted) ready.complete();
            case 'text.delta':
              output.write(event['text']);
            case 'response.done':
              if (!done.isCompleted) done.complete(event);
          }
        })
        .listen(
          null,
          onError: (Object error, StackTrace stack) {
            if (!ready.isCompleted) {
              ready.completeError(error, stack);
            } else if (!done.isCompleted) {
              done.completeError(error, stack);
            }
          },
        );
    addTearDown(subscription.cancel);

    socket.sendJson(
      clientEvent('session.configure', {
        'protocol_version': 1,
        'input_format': 'pcm16_16000_mono',
        'output_format': 'pcm16_24000_mono',
      }),
    );
    await ready.future.timeout(const Duration(seconds: 15));

    Future<String> ask(String prompt) async {
      output = StringBuffer();
      done = Completer<Map<String, dynamic>>();
      socket.sendJson(clientEvent('input.text', {'text': prompt}));
      final event = await done.future.timeout(const Duration(seconds: 60));
      expect(event['execution_status'], 'completed');
      return output.toString();
    }

    expect(await ask('根据记忆，我希望你怎么称呼我？只回答称呼。'), contains('青竹七号'));
  });
}
