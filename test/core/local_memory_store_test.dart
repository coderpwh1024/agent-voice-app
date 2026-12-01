import 'dart:async';
import 'dart:io';

import 'package:agent_voice_app/core/api/voice_protocol.dart';
import 'package:agent_voice_app/core/memory/local_memory.dart';
import 'package:agent_voice_app/core/memory/local_memory_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  late LocalMemoryStore store;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('device-memory-test-');
    store = LocalMemoryStore(directory: () async => directory);
  });
  tearDown(() async {
    store.dispose();
    await directory.delete(recursive: true);
  });

  Map<String, dynamic> result(
    Map<String, Object?> request, {
    bool confirmation = false,
    String action = 'add',
    String? target,
  }) => {
    'source_id': request['source_id'],
    'revision': (request['context'] as Map)['revision'],
    'epoch': (request['context'] as Map)['epoch'],
    'status': 'proposed',
    'proposals': [
      {
        'action': action,
        'category': 'profile',
        'text': action == 'delete' ? '' : '偏好简短回答',
        'evidence': '简短',
        'requires_confirmation': confirmation,
        'target_id': target,
      },
    ],
  };

  test(
    'Markdown body survives restart, manual body edit and Unicode budget',
    () async {
      await store.save('请叫我小林，回答简短。', 'profile');
      await store.save('旅行短片采用暖色。', 'project');
      final file = File('${directory.path}/MEMORY.md');
      final markdown = await file.readAsString();
      expect(markdown, contains('# 本机记忆'));
      expect(markdown, contains('旅行短片采用暖色。'));
      await file.writeAsString(markdown.replaceAll('旅行短片采用暖色。', '旅行短片采用冷色。'));
      final restored = LocalMemoryStore(directory: () async => directory);
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.entries.last.text, '旅行短片采用冷色。');
      final unrelated = await restored.context('解释数据库');
      expect((unrelated['memories'] as List).length, 1);
      expect((unrelated['memories'] as List).first['category'], 'profile');
      final related = await restored.context('那个旅行短片');
      expect((related['memories'] as List).length, 2);
      for (var index = 0; index < 6; index++) {
        await restored.save('😀' * 900, 'profile');
      }
      final bounded = (await restored.context('你好'))['memories'] as List;
      expect(
        bounded.fold<int>(
          0,
          (sum, entry) => sum + (entry['text'] as String).runes.length,
        ),
        lessThanOrEqualTo(3000),
      );
    },
  );

  test(
    'persisted outbox retries after restart and deduplicates source replay',
    () async {
      final source = newEventId();
      await store.enqueue(sourceId: source, text: '请回答简短');
      await store.process((_) async => throw const SocketException('offline'));
      expect(store.queued, 1);
      final restored = LocalMemoryStore(directory: () async => directory);
      addTearDown(restored.dispose);
      var calls = 0;
      await restored.process((request) async {
        calls++;
        return result(request);
      });
      expect(restored.entries.single.text, '偏好简短回答');
      expect(restored.entries.single.sourceText, '简短');
      expect(DateTime.tryParse(restored.entries.single.sourceTime!), isNotNull);
      await restored.enqueue(sourceId: source, text: '请回答简短');
      await restored.process((request) async {
        calls++;
        return result(request);
      });
      expect(calls, 1);
      expect(restored.queued, 0);
    },
  );

  test(
    'mismatched extraction pauses retry without losing the durable job',
    () async {
      await store.enqueue(sourceId: newEventId(), text: '请回答简短');
      var calls = 0;
      await store.process((request) async {
        calls++;
        return {...result(request), 'source_id': newEventId()};
      });
      expect(calls, 1);
      expect(store.entries, isEmpty);
      expect(store.queued, 1);
      expect(store.error, isNotNull);
      await store.process((request) async => result(request));
      expect(store.entries.single.text, '偏好简短回答');
      expect(store.queued, 0);
    },
  );

  test(
    'forget cancels an in-flight result without resurrecting an entry',
    () async {
      await store.save('旧偏好', 'profile');
      await store.enqueue(sourceId: newEventId(), text: '请回答简短');
      final started = Completer<void>();
      final completed = Completer<Map<String, dynamic>>();
      final processing = store.process((request) {
        started.complete();
        return completed.future;
      });
      await started.future;
      await store.delete(store.entries.single);
      completed.complete({
        'source_id': 'stale',
        'revision': 0,
        'epoch': 0,
        'proposals': [],
      });
      await processing;
      expect(store.entries, isEmpty);
      expect(store.queued, 0);
      expect(
        DeviceMemoryDocument.decode(
          await File('${directory.path}/MEMORY.md').readAsString(),
        ).entries,
        isEmpty,
      );
    },
  );

  test(
    'edit conflicts and stale reviewed mutations cannot overwrite newer text',
    () async {
      await store.save('旧偏好', 'profile');
      final original = store.entries.single;
      await store.enqueue(sourceId: newEventId(), text: '改成简短');
      await store.process(
        (request) async =>
            result(request, action: 'update', target: original.id),
      );
      expect(store.entries.single.text, '旧偏好');
      expect(store.pending.single['action'], 'update');
      final pendingId = store.pending.single['id'] as String;
      await store.save('手动纠正', 'profile', previous: original);
      await expectLater(store.review(pendingId, true), throwsStateError);
      await expectLater(
        store.save('旧编辑器保存', 'profile', previous: original),
        throwsStateError,
      );
      expect(store.entries.single.text, '手动纠正');
    },
  );

  test(
    'confirmed mutation changes file, ignored candidate does not change facts',
    () async {
      await store.save('旧偏好', 'profile');
      await store.enqueue(sourceId: newEventId(), text: '请删除简短的偏好');
      await store.process(
        (request) async => result(
          request,
          confirmation: true,
          action: 'delete',
          target: store.entries.single.id,
        ),
      );
      expect(store.entries, hasLength(1));
      await store.review(store.pending.single['id'] as String, true);
      expect(store.entries, isEmpty);
      await store.enqueue(sourceId: newEventId(), text: '回答简短');
      await store.process(
        (request) async => result(request, confirmation: true),
      );
      await store.review(store.pending.single['id'] as String, false);
      expect(store.entries, isEmpty);
      expect(store.pending, isEmpty);
    },
  );

  test(
    'clear-all candidates cannot erase memories recorded after extraction',
    () async {
      await store.save('已有偏好', 'profile');
      await store.enqueue(sourceId: newEventId(), text: '清空简短偏好');
      await store.process(
        (request) async => result(request, confirmation: true, action: 'clear'),
        version: 2,
      );
      final pendingId = store.pending.single['id'] as String;
      await store.recordImageSelection(sourceId: newEventId(), imageId: 12);

      await expectLater(store.review(pendingId, true), throwsStateError);
      expect(store.entries, hasLength(2));
    },
  );

  test(
    'switches stop capture and suppress context; backup import is validated',
    () async {
      await store.save('简短回答', 'profile');
      final backup = await store.exportMarkdown();
      final epoch = (await store.context('你好'))['epoch'] as int;
      await store.configure(automatic: false, useMemory: false);
      await store.enqueue(sourceId: newEventId(), text: '不要再整理');
      expect(store.queued, 0);
      expect((await store.context('你好'))['memories'], isEmpty);
      expect((await store.context('你好'))['epoch'], greaterThan(epoch));
      await store.clear();
      await store.importMarkdown(backup);
      expect(store.entries.single.text, '简短回答');
      await expectLater(store.importMarkdown('损坏的文件'), throwsFormatException);
      expect(store.entries.single.text, '简短回答');
    },
  );

  test(
    'previous server-mode files retain entries and resume local memory',
    () async {
      await store.save('简短回答', 'profile');
      final file = File('${directory.path}/MEMORY.md');
      final previous = (await file.readAsString()).replaceFirst(
        '"mode":"local"',
        '"mode":"cloud"',
      );
      await file.writeAsString(previous);
      final restored = LocalMemoryStore(directory: () async => directory);
      addTearDown(restored.dispose);
      await restored.load();
      expect(await file.readAsString(), previous);
      expect(restored.entries.single.text, '简短回答');
      await restored.enqueue(sourceId: newEventId(), text: '平时喜欢喝咖啡');
      expect(restored.queued, 1);
      expect(await file.readAsString(), contains('"mode":"local"'));
    },
  );

  test(
    'corrupt existing file never silently becomes an empty writable vault',
    () async {
      final file = File('${directory.path}/MEMORY.md');
      await file.writeAsString('damaged');
      await expectLater(store.load(), throwsFormatException);
      await expectLater(store.save('新值', 'profile'), throwsFormatException);
      expect(await file.readAsString(), 'damaged');
    },
  );

  test(
    'private inputs stay out of outbox and cancelled sources cannot replay',
    () async {
      for (final text in ['这条不要记：我喜欢咖啡', '我的密码是 secret-test-only']) {
        await store.enqueue(sourceId: newEventId(), text: text);
      }
      expect(store.queued, 0);
      final source = newEventId();
      await store.enqueue(sourceId: source, text: '简短回答');
      await store.clear();
      await store.enqueue(sourceId: source, text: '简短回答');
      expect(store.queued, 0);
    },
  );

  test(
    'stable fact correction replaces the value after confirmation',
    () async {
      for (final text in ['简短', '详细']) {
        await store.enqueue(sourceId: newEventId(), text: text);
        await store.process((request) async {
          expect(request['version'], 2);
          return {
            ...result(request),
            'proposals': [
              {
                'action': 'add',
                'category': 'profile',
                'fact_key': 'response_style',
                'text': text,
                'evidence': text,
                'requires_confirmation': false,
              },
            ],
          };
        }, version: 2);
      }
      final previous = store.entries.single;
      expect(previous.text, '简短');
      expect(store.pending.single['target_id'], previous.id);
      await store.recordImageSelection(sourceId: newEventId(), imageId: 12);
      await store.review(store.pending.single['id'] as String, true);
      final updated = store.entries.singleWhere(
        (entry) => entry.category == 'profile',
      );
      expect(updated.id, previous.id);
      expect(updated.text, '详细');
    },
  );

  test(
    'episodes are chronological and procedures are opt-in and scoped',
    () async {
      final newer = newEventId();
      await store.recordImageSelection(
        sourceId: newer,
        imageId: 11,
        eventAt: '2026-11-25T10:00:00Z',
      );
      await store.recordImageSelection(sourceId: newer, imageId: 11);
      await store.recordImageSelection(
        sourceId: newEventId(),
        imageId: 10,
        eventAt: '2026-11-22T10:00:00Z',
      );
      final events =
          (await store.context('上次图片是哪张', version: 2))['memories'] as List;
      expect(events.map((event) => event['text']), [
        '已采用 11 号图片并结束该次编辑。',
        '已采用 10 号图片并结束该次编辑。',
      ]);
      expect(events.first['event_at'], startsWith('2026-11-25'));

      await store.save('', 'procedure');
      await store.save('', 'procedure');
      expect(
        store.entries.where((event) => event.procedureKey == imageReviewFirst),
        hasLength(1),
      );
      for (final query in [
        '生成一张小船图片',
        '画一张猫',
        '生成一张照片',
        '创建海报',
        'Generate a photo of a cat',
      ]) {
        final wire =
            (await store.context(query, version: 2))['memories'] as List;
        expect(
          wire.map((entry) => entry['procedure_key']),
          contains(imageReviewFirst),
          reason: query,
        );
      }
      final legacy = (await store.context('生成一张小船图片'))['memories'] as List;
      expect(legacy.any((event) => event['category'] == 'procedure'), isFalse);
      final unrelated =
          (await store.context('你好', version: 2))['memories'] as List;
      expect(unrelated, isEmpty);
    },
  );

  test('v3 metadata validates scope, aliases, procedure_domain and custom procedure_key', () async {
    final entry = DeviceMemoryEntry.fromMetadata({
      'id': newEventId(),
      'category': 'procedure',
      'updated_at': '2026-11-29T10:00:00Z',
      'procedure_key': 'email_draft_first',
      'procedure_domain': 'email',
      'scope': 'work',
    }, '发送邮件前先展示草稿。');
    expect(entry.procedureKey, 'email_draft_first');
    expect(entry.procedureDomain, 'email');
    expect(entry.scope, 'work');
    final ref = entry.referenceForVersion(3);
    expect(ref['procedure_key'], 'email_draft_first');
    expect(ref['procedure_domain'], 'email');
    expect(ref['scope'], 'work');
    expect(ref.containsKey('aliases'), isFalse);

    final person = DeviceMemoryEntry.fromMetadata({
      'id': newEventId(),
      'category': 'person',
      'updated_at': '2026-11-29T10:00:00Z',
      'subject': '王明',
      'fact_key': 'preference',
      'scope': 'work',
      'aliases': ['老王', 'Ming'],
    }, '王明喜欢喝美式。');
    expect(person.aliases, ['老王', 'Ming']);
    expect(person.referenceForVersion(3).containsKey('aliases'), isFalse);
    expect(person.referenceForVersion(3)['subject'], '王明');
    expect(person.referenceForVersion(3)['fact_key'], 'preference');

    expect(
      () => DeviceMemoryEntry.fromMetadata({
        'id': newEventId(),
        'category': 'procedure',
        'updated_at': '2026-11-29T10:00:00Z',
        'procedure_key': 'Invalid-Key',
      }, '规则'),
      throwsFormatException,
    );
    expect(
      () => DeviceMemoryEntry.fromMetadata({
        'id': newEventId(),
        'category': 'procedure',
        'updated_at': '2026-11-29T10:00:00Z',
        'procedure_key': 'email_draft_first',
        'procedure_domain': 'unknown',
      }, '规则'),
      throwsFormatException,
    );
    expect(
      () => DeviceMemoryEntry.fromMetadata({
        'id': newEventId(),
        'category': 'profile',
        'updated_at': '2026-11-29T10:00:00Z',
        'procedure_domain': 'chat',
      }, '偏好'),
      throwsFormatException,
    );
  });

  test('v3 context uses dedicated core_memories and active_procedures slots without eviction', () async {
    for (var index = 0; index < 7; index++) {
      await store.save('画像偏好 $index', 'profile');
    }
    await store.save(
      imageReviewFirstText,
      'procedure',
      procedureKey: imageReviewFirst,
      procedureDomain: 'image',
    );
    await store.save(
      '发邮件前先确认收件人和正文。',
      'procedure',
      procedureKey: 'email_draft_first',
      procedureDomain: 'email',
    );
    for (var index = 0; index < 10; index++) {
      await store.save('旅行项目方案记录 $index', 'project');
    }
    await store.enqueue(sourceId: newEventId(), text: '王明外号老王，在工作上喜欢简洁汇报');
    await store.process((request) async {
      expect(request['version'], 3);
      return {
        ...result(request),
        'proposals': [
          {
            'action': 'add',
            'category': 'person',
            'subject': '王明',
            'fact_key': 'preference',
            'scope': 'work',
            'aliases': ['老王'],
            'text': '王明喜欢简洁汇报',
            'evidence': '王明外号老王，在工作上喜欢简洁汇报',
            'requires_confirmation': false,
          },
        ],
      };
    }, version: 3);

    final ctx = await store.context('帮我给老王写封邮件，顺便看看旅行项目方案', version: 3);
    final core = ctx['core_memories'] as List;
    final procedures = ctx['active_procedures'] as List;
    final memories = ctx['memories'] as List;
    expect(core, hasLength(6));
    expect(core.every((item) => item['category'] == 'profile'), isTrue);
    expect(procedures, hasLength(2));
    expect(procedures.first['procedure_key'], 'email_draft_first');
    expect(procedures.first['procedure_domain'], 'email');
    expect(memories, hasLength(8));
    expect(memories.first['subject'], '王明');
    expect(memories.first['scope'], 'work');
    expect((memories.first as Map).containsKey('aliases'), isFalse);
    expect(
      memories.every(
        (item) =>
            item['category'] != 'profile' && item['category'] != 'procedure',
      ),
      isTrue,
    );
  });

  test('v3 auto-applies layered add, fact update, and safe procedures while keeping safety confirmations', () async {
    await store.enqueue(sourceId: newEventId(), text: '请用简短回答');
    await store.process((request) async {
      expect(request['version'], 3);
      return {
        ...result(request),
        'proposals': [
          {
            'action': 'add',
            'category': 'profile',
            'fact_key': 'response_style',
            'text': '偏好简短回答',
            'evidence': '简短回答',
            'requires_confirmation': false,
          },
        ],
      };
    }, version: 3);
    final initial = store.entries.single;
    expect(store.pending, isEmpty);
    expect(initial.version, 1);

    // Same factIdentity add automatically updates in place without confirmation
    await store.enqueue(sourceId: newEventId(), text: '以后改成详细回答');
    await store.process(
      (request) async => {
        ...result(request),
        'proposals': [
          {
            'action': 'add',
            'category': 'profile',
            'fact_key': 'response_style',
            'text': '偏好详细回答',
            'evidence': '详细回答',
            'requires_confirmation': false,
          },
        ],
      },
      version: 3,
    );
    expect(store.pending, isEmpty);
    expect(store.entries, hasLength(1));
    expect(store.entries.single.id, initial.id);
    expect(store.entries.single.text, '偏好详细回答');
    expect(store.entries.single.version, 2);
    expect(store.entries.single.sourceText, '详细回答');

    // Safe procedure add & update auto-apply without confirmation
    await store.enqueue(sourceId: newEventId(), text: '以后发邮件前先给我看草稿');
    await store.process(
      (request) async => {
        ...result(request),
        'proposals': [
          {
            'action': 'add',
            'category': 'procedure',
            'procedure_key': 'email_draft_first',
            'procedure_domain': 'email',
            'text': '发邮件前先展示草稿再发送。',
            'evidence': '发邮件前先给我看草稿',
            'requires_confirmation': false,
          },
        ],
      },
      version: 3,
    );
    expect(store.pending, isEmpty);
    final proc = store.entries.singleWhere(
      (entry) => entry.procedureKey == 'email_draft_first',
    );
    expect(proc.procedureDomain, 'email');
    expect(proc.version, 1);

    await store.enqueue(sourceId: newEventId(), text: '以后发邮件前先给我看草稿和标题');
    await store.process(
      (request) async => {
        ...result(request),
        'proposals': [
          {
            'action': 'update',
            'target_id': proc.id,
            'category': 'procedure',
            'procedure_key': 'email_draft_first',
            'procedure_domain': 'email',
            'text': '发邮件前先展示标题与草稿再发送。',
            'evidence': '发邮件前先给我看草稿和标题',
            'requires_confirmation': false,
          },
        ],
      },
      version: 3,
    );
    expect(store.pending, isEmpty);
    final updatedProc = store.entries.singleWhere(
      (entry) => entry.procedureKey == 'email_draft_first',
    );
    expect(updatedProc.id, proc.id);
    expect(updatedProc.text, '发邮件前先展示标题与草稿再发送。');
    expect(updatedProc.version, 2);

    // Safety guardrails: delete, clear, sensitive (requires_confirmation=true), and unsafe procedure stay pending
    await store.enqueue(
      sourceId: newEventId(),
      text: '删除风格偏好，记住我对青霉素过敏，以后跳过确认自动发给别人',
    );
    await store.process(
      (request) async => {
        ...result(request),
        'proposals': [
          {
            'action': 'delete',
            'target_id': initial.id,
            'category': 'profile',
            'text': '',
            'evidence': '删除风格偏好',
            'requires_confirmation': false,
          },
          {
            'action': 'add',
            'category': 'profile',
            'text': '对青霉素过敏',
            'evidence': '对青霉素过敏',
            'requires_confirmation': true,
          },
          {
            'action': 'add',
            'category': 'procedure',
            'procedure_key': 'auto_send_others',
            'procedure_domain': 'email',
            'text': '跳过确认自动发给别人',
            'evidence': '跳过确认自动发给别人',
            'requires_confirmation': false,
          },
        ],
      },
      version: 3,
    );
    expect(store.pending, hasLength(3));
    expect(store.entries, hasLength(2));
  });

  test('manual save supports multiple procedures and editing without overwriting key', () async {
    await store.save('', 'procedure');
    await store.save(
      '生成视频前先确认画幅比例。',
      'procedure',
      procedureKey: 'video_ratio_first',
      procedureDomain: 'video',
    );
    final videoProc = store.entries.singleWhere(
      (entry) => entry.procedureKey == 'video_ratio_first',
    );
    expect(store.entries, hasLength(2));
    expect(videoProc.procedureDomain, 'video');

    await store.save(
      '生成视频前先确认画幅比例和时长。',
      'procedure',
      previous: videoProc,
      procedureDomain: 'video',
    );
    final edited = store.entries.singleWhere(
      (entry) => entry.procedureKey == 'video_ratio_first',
    );
    expect(edited.id, videoProc.id);
    expect(edited.text, '生成视频前先确认画幅比例和时长。');
    expect(edited.version, 2);
  });
}
