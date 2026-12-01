import 'package:agent_voice_app/core/api/api_client.dart';
import 'package:agent_voice_app/core/api/layered_memory_models.dart';
import 'package:agent_voice_app/core/config/app_config.dart';
import 'package:agent_voice_app/core/theme/app_theme.dart';
import 'package:agent_voice_app/features/memories/layered_memories_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _config = AppConfig(
  baseUrl: 'http://127.0.0.1:8000',
  accessToken: 'test-token',
  userId: '42',
);

final _t0 = DateTime.utc(2026, 10, 1, 8, 0);
final _t1 = DateTime.utc(2026, 10, 2, 10, 30);

LayeredMemoryItem _item({
  required String id,
  required String layer,
  required String category,
  required String text,
  String scope = 'global',
  String? subject,
  List<String> aliases = const [],
  String? factKey,
  String? topic,
  String? procedureKey,
  String? procedureDomain,
  bool enabled = true,
  bool requiresConfirmation = false,
  String intentStatus = 'none',
  String? evidence,
  String? sourceThreadId,
  DateTime? validTo,
  String? supersededBy,
  int revision = 1,
}) => LayeredMemoryItem(
  id: id,
  userId: '42',
  layer: layer,
  category: category,
  scope: scope,
  text: text,
  evidence: evidence,
  subject: subject,
  aliases: aliases,
  factKey: factKey,
  topic: topic,
  procedureKey: procedureKey,
  procedureDomain: procedureDomain,
  enabled: enabled,
  requiresConfirmation: requiresConfirmation,
  intentStatus: intentStatus,
  sourceThreadId: sourceThreadId,
  eventAt: layer == 'episodic' ? _t0 : null,
  validFrom: _t0,
  validTo: validTo,
  supersededBy: supersededBy,
  ingestedAt: _t0,
  updatedAt: _t1,
  revision: revision,
);

List<LayeredMemoryItem> _fullSampleItems() => [
  _item(
    id: 'm-l1',
    layer: 'core_profile',
    category: 'profile',
    text: '称呼我为阿文，回答简洁直接',
    factKey: 'preferred_name',
    evidence: '以后叫我阿文就行',
    sourceThreadId: 'thread-1',
    revision: 2,
  ),
  _item(
    id: 'm-l2',
    layer: 'semantic_entity',
    category: 'project',
    scope: 'work',
    text: '星光平台将在下月完成语音链路灰度发布',
    subject: '星光平台',
    aliases: const ['Starlight', '星光'],
    factKey: 'status',
    evidence: '星光平台下月先走灰度',
  ),
  _item(
    id: 'm-l3',
    layer: 'episodic',
    category: 'episode',
    scope: 'personal',
    text: '周末准备整理杭州旅行相册并导出精选集',
    topic: 'image',
    intentStatus: 'planned',
  ),
  _item(
    id: 'm-l4-active',
    layer: 'procedural',
    category: 'procedure',
    scope: 'work',
    text: '发送项目周报邮件前先列出本周风险项',
    procedureKey: 'weekly_email_risk_first',
    procedureDomain: 'email',
    enabled: true,
    requiresConfirmation: false,
    revision: 3,
  ),
  _item(
    id: 'm-l4-pending',
    layer: 'procedural',
    category: 'procedure',
    text: '生成海报图片前先确认构图与配色方案',
    procedureKey: 'image_review_first',
    procedureDomain: 'image',
    enabled: false,
    requiresConfirmation: true,
    evidence: '以后画图前先给我看方案',
    revision: 1,
  ),
  _item(
    id: 'm-l5',
    layer: 'digest',
    category: 'digest',
    text: '近期重点围绕语音记忆架构与客户端联调推进',
  ),
];

LayeredMemorySummary _summaryFrom(List<LayeredMemoryItem> items) {
  final active = items.where((i) => i.isActive).toList();
  final inactive = items.where((i) => !i.isActive).toList();
  final pending = active.where((i) => i.isPendingProcedure).length;
  final scopes = items.map((i) => i.scope).toSet().toList()..sort();
  return LayeredMemorySummary(
    totalActive: active.length,
    totalInactive: inactive.length,
    pendingProcedures: pending,
    scopes: scopes,
    reflectionEnabled: true,
    archiveRecallEnabled: true,
    layers: [
      for (final l in LayeredMemoryLayer.values)
        LayeredMemoryLayerStat(
          layer: l.key,
          activeCount: active.where((i) => i.layer == l.key).length,
          inactiveCount: inactive.where((i) => i.layer == l.key).length,
          pendingConfirmationCount: active
              .where((i) => i.layer == l.key && i.isPendingProcedure)
              .length,
        ),
    ],
  );
}

class _ListCall {
  const _ListCall({
    this.layer,
    this.scope,
    this.query,
    this.includeInactive = false,
  });

  final String? layer;
  final String? scope;
  final String? query;
  final bool includeInactive;
}

class _UpdateCall {
  const _UpdateCall(this.id, this.patch);
  final String id;
  final LayeredMemoryPatch patch;
}

class _FakeLayeredMemoryApi extends AgentApiClient {
  _FakeLayeredMemoryApi({List<LayeredMemoryItem>? initialItems})
    : items = List.of(initialItems ?? _fullSampleItems()),
      super(_config);

  final List<LayeredMemoryItem> items;
  final listCalls = <_ListCall>[];
  final createdDrafts = <LayeredMemoryDraft>[];
  final updatedCalls = <_UpdateCall>[];
  final deletedIds = <String>[];
  final lineageCalls = <String>[];
  int summaryCalls = 0;
  int deleteAllCalls = 0;
  Object? nextUpdateError;
  Map<String, LayeredMemoryLineage> lineages = {};

  @override
  Future<LayeredMemorySummary> layeredMemorySummary() async {
    summaryCalls++;
    return _summaryFrom(items);
  }

  @override
  Future<LayeredMemoryListResult> listLayeredMemories({
    String? layer,
    String? category,
    String? scope,
    String? query,
    bool? enabled,
    bool includeInactive = false,
    int limit = 100,
  }) async {
    listCalls.add(
      _ListCall(
        layer: layer,
        scope: scope,
        query: query,
        includeInactive: includeInactive,
      ),
    );
    final q = query?.trim().toLowerCase() ?? '';
    final filtered = items
        .where((i) {
          if (!includeInactive && !i.isActive) return false;
          if (layer != null && i.layer != layer) return false;
          if (scope != null && i.scope != scope) return false;
          if (q.isNotEmpty) {
            final hay = [
              i.text,
              i.subject ?? '',
              i.evidence ?? '',
              ...i.aliases,
            ].join(' ').toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        })
        .toList(growable: false);
    return LayeredMemoryListResult(items: filtered, total: filtered.length);
  }

  @override
  Future<LayeredMemoryItem> createLayeredMemory(
    LayeredMemoryDraft draft,
  ) async {
    createdDrafts.add(draft);
    final created = _item(
      id: 'm-created-${createdDrafts.length}',
      layer: draft.layer,
      category: draft.category,
      scope: draft.scope,
      text: draft.text,
      subject: draft.subject,
      aliases: draft.aliases,
      factKey: draft.factKey,
      topic: draft.topic,
      procedureKey: draft.procedureKey,
      procedureDomain: draft.procedureDomain,
      enabled: draft.enabled,
      requiresConfirmation: draft.requiresConfirmation,
      intentStatus: draft.intentStatus,
    );
    items.add(created);
    return created;
  }

  @override
  Future<LayeredMemoryItem> updateLayeredMemory(
    String id,
    LayeredMemoryPatch patch,
  ) async {
    updatedCalls.add(_UpdateCall(id, patch));
    final err = nextUpdateError;
    if (err != null) {
      nextUpdateError = null;
      throw err;
    }
    final idx = items.indexWhere((i) => i.id == id);
    final cur = items[idx];
    final next = _item(
      id: cur.id,
      layer: cur.layer,
      category: cur.category,
      scope: patch.scope ?? cur.scope,
      text: patch.text ?? cur.text,
      subject: cur.subject,
      aliases: patch.aliases ?? cur.aliases,
      factKey: cur.factKey,
      topic: cur.topic,
      procedureKey: cur.procedureKey,
      procedureDomain: cur.procedureDomain,
      enabled: patch.enabled ?? cur.enabled,
      requiresConfirmation:
          patch.requiresConfirmation ?? cur.requiresConfirmation,
      intentStatus: patch.intentStatus ?? cur.intentStatus,
      evidence: cur.evidence,
      sourceThreadId: cur.sourceThreadId,
      revision: cur.revision + 1,
    );
    items[idx] = next;
    return next;
  }

  @override
  Future<int> deleteLayeredMemory(String id) async {
    deletedIds.add(id);
    items.removeWhere((i) => i.id == id);
    return 1;
  }

  @override
  Future<int> deleteAllLayeredMemories() async {
    deleteAllCalls++;
    final count = items.length;
    items.clear();
    return count;
  }

  @override
  Future<LayeredMemoryLineage> layeredMemoryLineage(String id) async {
    lineageCalls.add(id);
    final preset = lineages[id];
    if (preset != null) return preset;
    final current = items.firstWhere((i) => i.id == id);
    return LayeredMemoryLineage(current: current, history: [current]);
  }
}

Widget _app(
  Widget home, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) => MaterialApp(
  key: UniqueKey(),
  theme: AppTheme.build(brightness),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: home,
);

Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'renders editorial header, five-layer ladder, and toggles L2 filter',
    (tester) async {
      final api = _FakeLayeredMemoryApi();
      addTearDown(api.close);

      await tester.pumpWidget(
        _app(LayeredMemoriesPage(config: _config, api: api)),
      );
      await tester.pumpAndSettle();

      expect(find.text('CLOUD LAYERED MEMORY'), findsOneWidget);
      expect(find.text('长期记忆'), findsWidgets);
      expect(find.text('五层记忆结构'), findsOneWidget);

      for (final layer in LayeredMemoryLayer.values) {
        expect(find.text(layer.code), findsOneWidget);
        expect(find.text(layer.label), findsWidgets);
      }
      expect(find.text('1 条'), findsWidgets);
      expect(find.text('2 条'), findsWidgets);
      expect(api.listCalls.last.layer, isNull);

      await _scrollAndTap(tester, find.text('L2'));
      expect(api.listCalls.last.layer, 'semantic_entity');
      expect(find.text('查看全部'), findsOneWidget);

      await _scrollAndTap(tester, find.text('查看全部'));
      expect(api.listCalls.last.layer, isNull);
      expect(find.text('查看全部'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'approves pending procedure and toggles active L4 procedure switch',
    (tester) async {
      final api = _FakeLayeredMemoryApi();
      addTearDown(api.close);

      await tester.pumpWidget(
        _app(LayeredMemoriesPage(config: _config, api: api)),
      );
      await tester.pumpAndSettle();

      expect(find.text('PENDING PROCEDURES'), findsOneWidget);
      expect(find.text('待启用流程'), findsOneWidget);

      await _scrollAndTap(tester, find.text('启用规则'));
      expect(api.updatedCalls.length, 1);
      expect(api.updatedCalls.single.id, 'm-l4-pending');
      expect(api.updatedCalls.single.patch.toJson(), {
        'enabled': true,
        'requires_confirmation': false,
        'expected_revision': 1,
      });

      final toggle = find.byType(Switch).first;
      await _scrollAndTap(tester, toggle);
      expect(api.updatedCalls.length, 2);
      expect(api.updatedCalls.last.id, 'm-l4-active');
      expect(api.updatedCalls.last.patch.toJson(), {
        'enabled': false,
        'expected_revision': 3,
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'supports keyword search, inactive history filter, and lineage sheet',
    (tester) async {
      final currentL1 = _item(
        id: 'm-l1',
        layer: 'core_profile',
        category: 'profile',
        text: '称呼我为阿文，回答简洁直接',
        factKey: 'preferred_name',
        evidence: '以后叫我阿文就行',
        revision: 2,
      );
      final oldL1 = _item(
        id: 'm-l1-v1',
        layer: 'core_profile',
        category: 'profile',
        text: '早期偏好使用正式敬语回复',
        factKey: 'preferred_name',
        evidence: '请用敬语交流',
        validTo: _t1,
        supersededBy: 'm-l1',
        revision: 1,
      );
      final api = _FakeLayeredMemoryApi(
        initialItems: [currentL1, oldL1, _fullSampleItems()[1]],
      );
      api.lineages['m-l1'] = LayeredMemoryLineage(
        current: currentL1,
        history: [currentL1, oldL1],
      );
      addTearDown(api.close);

      await tester.pumpWidget(
        _app(LayeredMemoriesPage(config: _config, api: api)),
      );
      await tester.pumpAndSettle();

      final searchField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '搜索记忆正文、人物、项目或原话',
      );
      await tester.ensureVisible(searchField);
      await tester.enterText(searchField, '星光');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(api.listCalls.last.query, '星光');
      expect(find.text('星光平台将在下月完成语音链路灰度发布'), findsOneWidget);

      await _scrollAndTap(tester, find.byTooltip('清空搜索'));
      expect(api.listCalls.last.query, '');

      await _scrollAndTap(tester, find.text('包含历史版本'));
      expect(api.listCalls.last.includeInactive, isTrue);
      expect(find.text('早期偏好使用正式敬语回复'), findsOneWidget);

      await _scrollAndTap(tester, find.text('版本脉络').first);
      expect(api.lineageCalls, ['m-l1']);
      expect(find.text('版本演进脉络'), findsOneWidget);
      expect(find.text('当前生效'), findsOneWidget);
      expect(find.text('历史版本 #2'), findsOneWidget);
      expect(find.text('早期偏好使用正式敬语回复'), findsWidgets);

      await tester.tap(find.byTooltip('关闭版本脉络'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'creates, edits with 409 conflict recovery, forgets one, and clears all',
    (tester) async {
      final api = _FakeLayeredMemoryApi(initialItems: [_fullSampleItems()[0]]);
      addTearDown(api.close);

      await tester.pumpWidget(
        _app(LayeredMemoriesPage(config: _config, api: api)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('新增记忆'));
      await tester.pumpAndSettle();
      expect(find.text('新增云端记忆'), findsOneWidget);
      await tester.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == '记忆正文',
        ),
        '习惯在周五下午复盘',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.tap(find.text('保存至云端'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(api.createdDrafts.single.text, '习惯在周五下午复盘');
      expect(find.text('习惯在周五下午复盘'), findsOneWidget);

      await _scrollAndTap(tester, find.text('编辑').first);
      expect(find.text('编辑记忆'), findsOneWidget);
      await tester.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == '记忆正文',
        ),
        '称呼我为阿文，优先给结论',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.tap(find.text('保存修改'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(api.updatedCalls.single.patch.text, '称呼我为阿文，优先给结论');
      expect(api.updatedCalls.single.patch.expectedRevision, 2);
      expect(find.text('称呼我为阿文，优先给结论'), findsOneWidget);

      final summaryBefore409 = api.summaryCalls;
      final listBefore409 = api.listCalls.length;
      api.nextUpdateError = const ApiException(409, 'revision mismatch');
      await _scrollAndTap(tester, find.text('编辑').first);
      await tester.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == '记忆正文',
        ),
        '触发版本冲突的修改',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.tap(find.text('保存修改'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('该记忆已在其他端更新，已为你刷新最新内容'), findsOneWidget);
      expect(api.summaryCalls, greaterThan(summaryBefore409));
      expect(api.listCalls.length, greaterThan(listBefore409));

      await _scrollAndTap(tester, find.text('遗忘').first);
      expect(find.text('遗忘这条记忆？'), findsOneWidget);
      await tester.tap(find.text('确认遗忘'));
      await tester.pumpAndSettle();
      expect(api.deletedIds, ['m-l1']);

      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空全部云端记忆'));
      await tester.pumpAndSettle();
      expect(find.text('清空全部云端记忆？'), findsOneWidget);
      await tester.tap(find.text('全部清空'));
      await tester.pumpAndSettle();
      expect(api.deleteAllCalls, 1);
      expect(find.text('云端暂无长期记忆'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      '320px width and 200% text scale render without overflow ($brightness) and keep 48x48 targets',
      (tester) async {
        tester.view.physicalSize = const Size(320, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final api = _FakeLayeredMemoryApi();
        addTearDown(api.close);

        await tester.pumpWidget(
          _app(
            LayeredMemoriesPage(config: _config, api: api),
            brightness: brightness,
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('待启用流程'), findsOneWidget);
        for (final layer in LayeredMemoryLayer.values) {
          expect(find.text(layer.code), findsOneWidget);
        }

        for (final tooltip in ['新增记忆', '刷新记忆', '更多操作', '搜索记忆']) {
          final target = find.byTooltip(tooltip);
          expect(target, findsOneWidget);
          final size = tester.getSize(target);
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }

        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -1400),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
