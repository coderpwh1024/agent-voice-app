import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/layered_memory_models.dart';
import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/editorial_widgets.dart';
import '../conversations/chat_record_widgets.dart';
import 'layered_memory_cards.dart';
import 'layered_memory_sheets.dart';
import 'memory_widgets.dart';

const _lineageLayers = {'core_profile', 'semantic_entity', 'digest'};
Widget _col(List<Widget> c, [double g = 12]) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  spacing: g,
  children: c,
);
Widget _wrap(List<Widget> c) => Wrap(
  spacing: 8,
  runSpacing: 8,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: c,
);
Widget _ib(String t, IconData i, VoidCallback? f, [double? s]) => IconButton(
  tooltip: t,
  onPressed: f,
  icon: Icon(i, size: s),
);
Widget _badge(String t, {bool dot = false, bool subtle = false}) =>
    MemoryBadge(label: t, leadingDot: dot, subtle: subtle);
Widget _chip(String t, bool on, VoidCallback f, [bool s = false]) =>
    MemoryFilterChip(label: t, selected: on, subtle: s, onTap: f);
TextStyle _ts(Color c, double z, [FontWeight? w]) =>
    TextStyle(color: c, fontSize: z, fontWeight: w, height: 1.65);
Text _t(String s, Color c, double z, [FontWeight? w]) =>
    Text(s, style: _ts(c, z, w));

class LayeredMemoriesPage extends StatefulWidget {
  const LayeredMemoriesPage({super.key, required this.config, this.api});
  final AppConfig config;
  final AgentApiClient? api;
  @override
  State<LayeredMemoriesPage> createState() => _LayeredMemoriesPageState();
}

class _LayeredMemoriesPageState extends State<LayeredMemoriesPage> {
  late final AgentApiClient _api;
  final _search = TextEditingController();
  final _expanded = <String>{};
  LayeredMemorySummary? _summary;
  List<LayeredMemoryItem> _items = const [];
  String? _layer, _scope, _error;
  String _query = '';
  bool _includeInactive = false, _loading = false, _busy = false;
  int _generation = 0;

  bool get _signedIn =>
      widget.api != null || widget.config.accessToken.trim().isNotEmpty;
  bool get _filtered =>
      _layer != null || _scope != null || _query.isNotEmpty || _includeInactive;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? AgentApiClient(widget.config);
    _signedIn ? _refresh() : _error = '请先登录账号，再查看或管理云端长期记忆。';
  }

  @override
  void dispose() {
    _search.dispose();
    if (widget.api == null) _api.close();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!_signedIn) return;
    final gen = ++_generation;
    setState(() {
      _loading = _summary == null && _items.isEmpty;
      _error = null;
    });
    try {
      final res = await Future.wait<Object>([
        _api.layeredMemorySummary(),
        _api.listLayeredMemories(
          layer: _layer,
          scope: _scope,
          query: _query,
          includeInactive: _includeInactive,
          limit: 200,
        ),
      ]);
      if (!mounted || gen != _generation) return;
      _summary = res[0] as LayeredMemorySummary;
      _items = (res[1] as LayeredMemoryListResult).items;
    } catch (e) {
      if (!mounted || gen != _generation) return;
      _error = _err(e, '读取云端长期记忆失败，请稍后重试。');
    }
    setState(() => _loading = false);
  }

  String _err(Object e, [String fb = '操作失败，请稍后重试。']) => e is! ApiException
      ? fb
      : switch (e.statusCode) {
          401 => '登录已过期，请返回个人主页重新登录。',
          403 => '当前账号无权访问云端记忆，请确认登录账号。',
          409 => '该记忆已在其他端更新，请刷新后重试。',
          503 => '云端分层记忆暂未开启，请稍后再试或联系管理员。',
          _ => e.message.trim().isNotEmpty ? e.message.trim() : fb,
        };

  void _snack(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));
  void _go(VoidCallback fn) {
    setState(fn);
    _refresh();
  }

  void _applySearch() => _go(() => _query = _search.text.trim());
  void _clearSearch() {
    _search.clear();
    _query.isNotEmpty ? _go(() => _query = '') : setState(() {});
  }

  void _setScope(String? s) => _go(() => _scope = _scope == s ? null : s);
  void _toggleHist() => _go(() => _includeInactive = !_includeInactive);
  void _reset() => _go(() {
    _search.clear();
    _layer = _scope = null;
    _query = '';
    _includeInactive = false;
  });

  Future<void> _mutate(Future<void> Function() fn, String done) async {
    if (_busy || !_signedIn) return;
    setState(() => _busy = true);
    try {
      await fn();
      if (!mounted) return;
      _snack(done);
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      final c = e is ApiException && e.statusCode == 409;
      _snack(c ? '该记忆已在其他端更新，已为你刷新最新内容' : _err(e));
      if (c) await _refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final d = await showCreateLayeredMemoryDialog(
      context,
      initialLayer: LayeredMemoryLayer.fromKey(_layer),
      existingScopes: _summary?.scopes ?? const [],
    );
    if (d == null || !mounted) return;
    await _mutate(() => _api.createLayeredMemory(d), '已保存至云端长期记忆');
  }

  Future<void> _setProc(LayeredMemoryItem i, bool on) => _mutate(
    () => _api.updateLayeredMemory(
      i.id,
      LayeredMemoryPatch(
        enabled: on,
        requiresConfirmation: on ? false : null,
        expectedRevision: i.revision,
      ),
    ),
    on ? '已启用该操作流程' : '已停用该操作流程',
  );
  Future<void> _edit(LayeredMemoryItem i) async {
    final p = await showEditLayeredMemoryDialog(context, item: i);
    final m = p?.toJson()?..remove('expected_revision');
    if (!mounted || m == null || m.isEmpty) return;
    await _mutate(() => _api.updateLayeredMemory(i.id, p!), '已更新该条记忆');
  }

  Future<void> _delete([LayeredMemoryItem? i]) async {
    final all = i == null;
    final ok = await showLayeredMemoryConfirmDialog(
      context,
      title: all ? '清空全部云端记忆？' : '遗忘这条记忆？',
      message: all ? '将移除全部五层云端长期记忆且无法恢复，请谨慎确认。' : '遗忘后这条记忆将不再参与对话召回。',
      confirmLabel: all ? '全部清空' : '确认遗忘',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _mutate(
      () => all
          ? _api.deleteAllLayeredMemories()
          : _api.deleteLayeredMemory(i.id),
      all ? '已清空全部云端记忆' : '已遗忘该条记忆',
    );
    if (all && _items.isEmpty) _expanded.clear();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette(context);
    final err = Theme.of(context).colorScheme.error;
    final canAct = !_busy && _signedIn;
    final busy = _loading || _busy;
    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        title: const Text('长期记忆'),
        actions: [
          _ib('新增记忆', Icons.bookmark_add_outlined, canAct ? _create : null),
          _ib('刷新记忆', Icons.refresh_rounded, busy ? null : _refresh),
          PopupMenuButton<int>(
            tooltip: '更多操作',
            enabled: canAct,
            onSelected: (_) => _delete(),
            itemBuilder: (_) => [
              PopupMenuItem(value: 0, child: _t('清空全部云端记忆', err, 14)),
            ],
          ),
        ],
      ),
      body: RecordLayout(
        child: RefreshIndicator.adaptive(
          onRefresh: _refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
                sliver: SliverToBoxAdapter(child: _content(p)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(AppPalette p) {
    final s = _summary;
    final pending = _items.where((i) => i.isPendingProcedure).toList();
    final ready = _signedIn && (s != null || !_loading && _error == null);
    return _col([
      const EditorialHeading(
        eyebrow: 'CLOUD LAYERED MEMORY',
        title: '长期记忆',
        subtitle: '按五层结构在云端持续沉淀，跨会话、跨设备可用。',
      ),
      if (s != null)
        _wrap([
          _badge('${s.totalActive} 条活跃记忆', dot: true),
          if (s.pendingProcedures > 0) _badge('${s.pendingProcedures} 项待启用流程'),
          if (s.totalInactive > 0) _badge('${s.totalInactive} 条历史版本'),
          if (s.reflectionEnabled) _badge('自动反思整理', subtle: true),
          if (s.archiveRecallEnabled) _badge('档案回查就绪', subtle: true),
        ]),
      Divider(color: p.border, height: 1),
      if (ready) ...[
        LayeredArchitecturePanel(
          summary: s,
          selectedLayer: _layer,
          onSelectLayer: (v) => v != _layer ? _go(() => _layer = v) : null,
        ),
        if ((_layer == null || _layer == 'procedural') && pending.isNotEmpty)
          PendingProceduresPanel(
            items: pending,
            busy: _busy,
            onApprove: (i) => _setProc(i, true),
            onForget: _delete,
          ),
        _filters(s?.scopes ?? const []),
      ],
      _body(p),
    ], 20);
  }

  Widget _filters(List<String> scopes) => _col([
    TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => _applySearch(),
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: '搜索记忆正文、人物、项目或原话',
        prefixIcon: _ib('搜索记忆', Icons.search_rounded, _applySearch, 20),
        suffixIcon: _search.text.isEmpty
            ? null
            : _ib('清空搜索', Icons.close_rounded, _clearSearch, 18),
      ),
    ),
    _wrap([
      if (scopes.length > 1) ...[
        _chip('全部作用域', _scope == null, () => _setScope(null)),
        for (final s in scopes)
          _chip(layeredMemoryScopeLabel(s), _scope == s, () => _setScope(s)),
      ],
      _chip('包含历史版本', _includeInactive, _toggleHist, true),
    ]),
  ]);
  Widget _body(AppPalette p) {
    if (_loading) return const MemoryLoading();
    if (_error != null) {
      return _col([
        MemoryNotice(message: _error!, error: _signedIn),
        if (_signedIn)
          OutlinedButton(onPressed: _refresh, child: const Text('重试')),
      ]);
    }
    if (_items.isEmpty) {
      return EditorialPanel(
        child: _col([
          _t(_filtered ? '没有匹配的云端记忆' : '云端暂无长期记忆', p.ink, 16, FontWeight.w500),
          _t(
            _filtered ? '当前筛选暂无记录，可清空后查看全部。' : '对话中的偏好会自动沉淀，也可手动记一条。',
            p.muted,
            13,
          ),
          _filtered
              ? OutlinedButton(onPressed: _reset, child: const Text('清空筛选'))
              : FilledButton(
                  onPressed: _busy ? null : _create,
                  child: const Text('新增一条记忆'),
                ),
        ]),
      );
    }
    return _col([
      for (final l in LayeredMemoryLayer.values)
        if (_items.where((i) => i.layer == l.key).toList() case final xs
            when xs.isNotEmpty || _layer == l.key)
          _col([
            EditorialEyebrow('${l.code} · ${l.englishLabel}'),
            _wrap([
              _t(l.label, p.ink, 17, FontWeight.w500),
              _badge('${xs.length} 条', subtle: true),
            ]),
            for (final i in xs) _card(i),
          ], 10),
    ], 22);
  }

  Widget _card(LayeredMemoryItem i) => LayeredMemoryCard(
    item: i,
    sourceExpanded: _expanded.contains(i.id),
    busy: _busy,
    onToggleSource: () =>
        setState(() => _expanded.remove(i.id) || _expanded.add(i.id)),
    onToggleEnabled: i.layer == 'procedural' && i.isActive
        ? (v) => _setProc(i, v)
        : null,
    onShowLineage: i.isSuperseded || _lineageLayers.contains(i.layer)
        ? () => showLayeredMemoryLineageSheet(context, api: _api, item: i)
        : null,
    onEdit: i.isActive ? () => _edit(i) : null,
    onForget: i.isActive ? () => _delete(i) : null,
  );
}
