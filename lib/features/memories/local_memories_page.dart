import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api/api_client.dart';
import '../../core/config/app_config.dart';
import '../../core/memory/local_memory.dart';
import '../../core/memory/local_memory_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/editorial_widgets.dart';
import '../conversations/chat_record_widgets.dart';
import 'memory_widgets.dart';

const _layers = [
  (
    eyebrow: 'SEMANTIC',
    title: '语义记忆',
    description: '核心画像、人物与项目事实',
    categories: ['profile', 'person', 'project'],
  ),
  (
    eyebrow: 'EPISODIC',
    title: '情景记忆',
    description: '过去发生的事',
    categories: ['episode'],
  ),
  (
    eyebrow: 'PROCEDURAL',
    title: '程序记忆',
    description: '可反复使用的流程',
    categories: ['procedure'],
  ),
];

class LocalMemoriesPage extends StatefulWidget {
  const LocalMemoriesPage({
    super.key,
    required this.config,
    this.store,
    this.api,
  });

  final AppConfig config;
  final LocalMemoryStore? store;
  final AgentApiClient? api;

  @override
  State<LocalMemoriesPage> createState() => _LocalMemoriesPageState();
}

class _LocalMemoriesPageState extends State<LocalMemoriesPage> {
  late final LocalMemoryStore _store;
  late final AgentApiClient _api;
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _expandedSources = <String>{};
  bool _loading = false, _busy = false, _settingsExpanded = false;
  String? _error;
  String _query = '', _category = 'all';

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? LocalMemoryStore.forConfig(widget.config);
    _api = widget.api ?? AgentApiClient(widget.config);
    _store.addListener(_changed);
    if (!_store.isLoaded) unawaited(_load());
  }

  void _changed() {
    if (!mounted) return;
    final activeIds = _store.entries.map((entry) => entry.id).toSet();
    _expandedSources.removeWhere((id) => !activeIds.contains(id));
    setState(() {});
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _store.load();
    } catch (_) {
      if (mounted) setState(() => _error = '无法读取手机上的记忆文件，请重试。');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    _searchController.dispose();
    if (widget.api == null) _api.close();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = switch (error) {
            StateError(:final message) => message,
            FormatException(:final message) => message,
            _ => '操作未完成，请核对后重试',
          },
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(
    String title,
    String message, {
    bool destructive = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          scrollable: true,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error,
                      foregroundColor: Theme.of(context).colorScheme.onError,
                    )
                  : null,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _edit([DeviceMemoryEntry? entry]) async {
    final editor = TextEditingController(text: entry?.text ?? '');
    var category = entry?.category ?? 'profile';
    var procedureDomain = entry?.procedureDomain ?? 'general';
    final canSuggestImageTemplate =
        entry == null &&
        !_store.entries.any((item) => item.procedureKey == imageReviewFirst);
    final route = DialogRoute<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(entry == null ? '添加记忆' : '编辑记忆'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '分类'),
                  items: memoryCategories
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(memoryCategoryLabels[value]!),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setDialogState(() => category = value!),
                ),
                if (category == 'procedure') ...[
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: procedureDomain,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: '适用范围'),
                    items: procedureDomains
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(procedureDomainLabels[value]!),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setDialogState(() => procedureDomain = value!),
                  ),
                ],
                const SizedBox(height: 16),
                TextField(
                  controller: editor,
                  onChanged: (_) => setDialogState(() {}),
                  minLines: 3,
                  maxLines: 8,
                  maxLength: 1000,
                  decoration: InputDecoration(
                    labelText: category == 'procedure' ? '流程规则' : '记忆内容',
                    hintText: category == 'procedure'
                        ? '例如：$imageReviewFirstText'
                        : '例如：日常回答尽量简短。',
                  ),
                ),
                if (category == 'procedure' && canSuggestImageTemplate)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setDialogState(() {
                        editor.text = imageReviewFirstText;
                        procedureDomain = 'image';
                      }),
                      child: const Text('填入“生图前先看方案”模板'),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: editor.text.trim().isNotEmpty
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: const Text('保存到手机'),
            ),
          ],
        ),
      ),
    );
    final saved = await Navigator.of(context, rootNavigator: true).push(route);
    final text = editor.text;
    await route.completed;
    editor.dispose();
    if (saved == true && mounted) {
      await _run(
        () => _store.save(
          text,
          category,
          previous: entry,
          procedureKey: category == 'procedure'
              ? (entry?.category == 'procedure'
                    ? entry?.procedureKey
                    : (text.trim() == imageReviewFirstText
                          ? imageReviewFirst
                          : null))
              : null,
          procedureDomain: category == 'procedure' ? procedureDomain : null,
        ),
      );
    }
  }

  Future<void> _import() async {
    final editor = TextEditingController();
    final route = DialogRoute<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('导入 Markdown'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('粘贴此前导出的完整文件。确认后替换本机有效记忆，并取消尚未完成的整理与候选。'),
              const SizedBox(height: 12),
              TextField(
                controller: editor,
                minLines: 4,
                maxLines: 10,
                decoration: const InputDecoration(labelText: 'Markdown 内容'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认替换'),
          ),
        ],
      ),
    );
    final accepted = await Navigator.of(
      context,
      rootNavigator: true,
    ).push(route);
    final markdown = editor.text;
    await route.completed;
    editor.dispose();
    if (accepted == true && mounted) {
      await _run(() => _store.importMarkdown(markdown));
    }
  }

  Future<void> _export() => _run(() async {
    if (!await _confirm(
      '复制记忆备份',
      '将记忆正文与来源复制为 Markdown。剪贴板可能被其他应用读取，请妥善保存后及时清除。',
    )) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: await _store.exportMarkdown()));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Markdown 已复制，请粘贴到你选择的安全位置备份')),
      );
    }
  });

  Future<void> _review(Map<String, dynamic> proposal) async {
    final action = proposal['action'] as String;
    final target = _store.entries
        .where((entry) => entry.id == proposal['target_id'])
        .firstOrNull;
    final label = switch (action) {
      'clear' => '清空全部记忆',
      'delete' => '删除记忆',
      'update' => '修改记忆',
      _ => '保存记忆',
    };
    final destructive = action == 'delete' || action == 'clear';
    final proposedText = (proposal['text'] as String? ?? '').trim();
    final sourceText = proposal['source_text'] as String?;
    final threadId = proposal['thread_id'] as String?;
    final sourceTime = proposal['source_time'] as String?;

    final accepted =
        await showDialog<bool>(
          context: context,
          builder: (context) {
            final palette = AppPalette(context);
            final labelStyle = TextStyle(
              color: palette.muted,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.4,
            );
            return AlertDialog(
              title: Text(label),
              scrollable: true,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (target != null) ...[
                    Text('当前记忆', style: labelStyle),
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.background,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: palette.border),
                      ),
                      child: Text(
                        target.text,
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 14,
                          height: 1.6,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (action == 'clear') ...[
                    Text(
                      '将清空当前全部 ${_store.entries.length} 条本机记忆。',
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 14,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (proposedText.isNotEmpty) ...[
                    Text(target != null ? '更新为' : '拟保存内容', style: labelStyle),
                    const SizedBox(height: 6),
                    Text(
                      proposedText,
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 15,
                        height: 1.65,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (sourceText != null ||
                      threadId != null ||
                      sourceTime != null)
                    MemorySourcePanel(
                      sourceText: sourceText,
                      threadId: threadId,
                      sourceTime: sourceTime,
                      compact: true,
                    ),
                  if (destructive) ...[
                    const SizedBox(height: 12),
                    Text('历史对话会保留。', style: labelStyle),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  style: destructive
                      ? FilledButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.error,
                          foregroundColor: Theme.of(context)
                              .colorScheme
                              .onError,
                        )
                      : null,
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('确认'),
                ),
              ],
            );
          },
        ) ??
        false;
    if (accepted && mounted) {
      await _run(() => _store.review(proposal['id'] as String, true));
    }
  }

  Future<void> _forget(DeviceMemoryEntry entry) async {
    if (await _confirm(
          '忘记这条信息',
          '将从这部手机删除这条记忆，并取消当前待整理内容。历史对话会保留。',
          destructive: true,
        ) &&
        mounted) {
      await _run(() => _store.delete(entry));
    }
  }

  void _toggleSource(String entryId) {
    setState(() {
      if (!_expandedSources.add(entryId)) {
        _expandedSources.remove(entryId);
      }
    });
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _category = 'all';
    });
  }

  @override
  Widget build(BuildContext context) {
    final canManage = _store.isLoaded && !_busy;
    final palette = AppPalette(context);
    final muted = TextStyle(color: palette.muted, fontSize: 13, height: 1.6);
    final entries =
        _store.entries.where((entry) => _matchesQuery(entry, _query)).toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final groups = [
      for (final layer in _layers)
        if (_category == 'all' ||
            _category == layer.title ||
            layer.categories.contains(_category))
          (
            layer: layer,
            items: entries
                .where(
                  (entry) =>
                      layer.categories.contains(entry.category) &&
                      (_category == 'all' ||
                          _category == layer.title ||
                          _category == entry.category),
                )
                .toList(),
          ),
    ];
    final hasMatches = groups.any((group) => group.items.isNotEmpty);
    final showSemanticSubFilters =
        _category == '语义记忆' ||
        const ['profile', 'person', 'project'].contains(_category);
    final isFiltered = _category != 'all' || _query.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('长期记忆'),
        actions: [
          IconButton(
            tooltip: '添加记忆',
            onPressed: canManage ? () => _edit() : null,
            icon: const Icon(Icons.bookmark_add_outlined),
          ),
          PopupMenuButton<String>(
            tooltip: '记忆管理',
            enabled: canManage,
            onSelected: (value) async {
              if (value == 'export') await _export();
              if (value == 'import') await _import();
              if (value == 'clear' &&
                  await _confirm(
                    '清空长期记忆',
                    '将清空这部手机上的全部记忆和待整理内容，无法撤销。历史对话会保留。',
                    destructive: true,
                  ) &&
                  mounted) {
                await _run(_store.clear);
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'export',
                child: Text('复制 Markdown 备份'),
              ),
              const PopupMenuItem(value: 'import', child: Text('导入 Markdown')),
              PopupMenuItem(
                value: 'clear',
                child: Text(
                  '清空长期记忆',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
          ),
        ],
      ),
      body: RecordLayout(
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              sliver: SliverList.list(
                children: [
                  const EditorialHeading(
                    eyebrow: 'ON-DEVICE MEMORY',
                    title: '留在身边',
                    subtitle: '事实、经历与常用流程，保存在这部手机。',
                  ),
                  if (_store.isLoaded) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        MemoryBadge(
                          label: '${_store.entries.length} 条已保存记忆',
                          leadingDot: true,
                        ),
                        if (_store.pending.isNotEmpty)
                          MemoryBadge(label: '${_store.pending.length} 项待确认'),
                        MemoryBadge(
                          label: _store.useMemory ? '回答时已启用' : '回答时已暂停',
                          subtle: true,
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 22),
                  Divider(color: palette.border, height: 1),
                  const SizedBox(height: 20),
                  if (_loading) const MemoryLoading(),
                  if (_error case final message?) ...[
                    MemoryNotice(message: message, error: true),
                    const SizedBox(height: 12),
                    if (!_store.isLoaded)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton(
                          onPressed: _load,
                          child: const Text('重新读取文件'),
                        ),
                      ),
                    const SizedBox(height: 16),
                  ],
                  if (_store.isLoaded) ...[
                    _MemorySettingsPanel(
                      expanded: _settingsExpanded,
                      automatic: _store.automatic,
                      useMemory: _store.useMemory,
                      canManage: canManage,
                      onToggle: () => setState(
                        () => _settingsExpanded = !_settingsExpanded,
                      ),
                      onAutomaticChanged: (value) =>
                          _run(() => _store.configure(automatic: value)),
                      onUseMemoryChanged: (value) =>
                          _run(() => _store.configure(useMemory: value)),
                    ),
                    if (_store.pending.isNotEmpty ||
                        _store.queued > 0 ||
                        _store.error != null) ...[
                      const SizedBox(height: 24),
                      const EditorialEyebrow('PENDING REVIEW'),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '待整理',
                            style: TextStyle(
                              color: palette.ink,
                              fontSize: 18,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          MemoryBadge(
                            label:
                                '${_store.pending.length} 项待确认 · ${_store.queued} 项待提炼',
                            subtle: true,
                          ),
                        ],
                      ),
                      if (_store.error case final message?) ...[
                        const SizedBox(height: 10),
                        MemoryNotice(message: message, error: true),
                      ],
                      if (_store.queued > 0 || _store.error != null) ...[
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            onPressed: canManage
                                ? () => _run(() async {
                                    final capabilities = await _api
                                        .capabilities();
                                    if (!capabilities.localMemory) {
                                      throw StateError('当前服务不支持整理手机上的长期记忆。');
                                    }
                                    await _store.process(
                                      _api.extractLocalMemories,
                                      version: capabilities.localMemoryVersion,
                                      coreSlots:
                                          capabilities.localMemoryCoreSlots,
                                      autoApplyLayered: capabilities
                                          .localMemoryAutoApplyLayered,
                                    );
                                  })
                                : null,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('重试整理'),
                          ),
                        ),
                      ],
                      for (final proposal in _store.pending)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: _PendingProposalCard(
                            proposal: proposal,
                            canManage: canManage,
                            onReview: () => _review(proposal),
                            onIgnore: () => _run(
                              () => _store.review(
                                proposal['id'] as String,
                                false,
                              ),
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 20),
                    TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        labelText: '搜索记忆',
                        fillColor: palette.surface,
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 20,
                          color: palette.muted,
                        ),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: '清空搜索',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: palette.muted,
                                ),
                              ),
                      ),
                      onChanged: (value) =>
                          setState(() => _query = value.trim().toLowerCase()),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        MemoryFilterChip(
                          label: '全部记忆',
                          selected: _category == 'all',
                          onTap: () => setState(() => _category = 'all'),
                        ),
                        for (final layer in _layers)
                          MemoryFilterChip(
                            label: layer.title,
                            selected:
                                _category == layer.title ||
                                layer.categories.contains(_category),
                            onTap: () =>
                                setState(() => _category = layer.title),
                          ),
                      ],
                    ),
                    if (showSemanticSubFilters) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          MemoryFilterChip(
                            label: '全部语义',
                            subtle: true,
                            selected: _category == '语义记忆',
                            onTap: () => setState(() => _category = '语义记忆'),
                          ),
                          for (final subCategory in const [
                            'profile',
                            'person',
                            'project',
                          ])
                            MemoryFilterChip(
                              label: memoryCategoryLabels[subCategory]!,
                              subtle: true,
                              selected: _category == subCategory,
                              onTap: () =>
                                  setState(() => _category = subCategory),
                            ),
                        ],
                      ),
                    ],
                    if (!hasMatches) ...[
                      RecordStatus(
                        icon: Icons.bookmark_border_rounded,
                        title: !isFiltered ? '还没有记忆' : '没有匹配的记忆',
                        description: !isFiltered
                            ? '可以手动添加，也可以在聊过之后回来看看。'
                            : '试试其他关键词或分类。',
                      ),
                      if (isFiltered)
                        Center(
                          child: OutlinedButton(
                            onPressed: _clearFilters,
                            child: const Text('查看全部记忆'),
                          ),
                        ),
                    ],
                  ],
                ],
              ),
            ),
            if (_store.isLoaded && hasMatches)
              for (final group in groups)
                if (group.items.isNotEmpty || !isFiltered)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              EditorialEyebrow(group.layer.eyebrow),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 10,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Semantics(
                                    header: true,
                                    child: Text(
                                      group.layer.title,
                                      style: TextStyle(
                                        color: palette.ink,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w500,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                  MemoryBadge(
                                    label: '${group.items.length} 条',
                                    subtle: true,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(group.layer.description, style: muted),
                              const SizedBox(height: 14),
                            ],
                          ),
                        ),
                        if (group.items.isEmpty)
                          SliverToBoxAdapter(
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                color: palette.background,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: palette.border),
                              ),
                              child: Text('这一层还没有记录。', style: muted),
                            ),
                          )
                        else
                          SliverList.builder(
                            itemCount: group.items.length,
                            itemBuilder: (context, index) {
                              final entry = group.items[index];
                              return _MemoryEntryCard(
                                key: ValueKey(entry.id),
                                entry: entry,
                                sourceExpanded: _expandedSources.contains(
                                  entry.id,
                                ),
                                onToggleSource: () => _toggleSource(entry.id),
                                onEdit: canManage ? () => _edit(entry) : null,
                                onForget: canManage
                                    ? () => _forget(entry)
                                    : null,
                              );
                            },
                          ),
                      ],
                    ),
                  ),
            const SliverToBoxAdapter(child: SizedBox(height: 36)),
          ],
        ),
      ),
    );
  }

  bool _matchesQuery(DeviceMemoryEntry entry, String query) {
    if (query.isEmpty) return true;
    final domainLabel = entry.procedureDomain == null
        ? null
        : procedureDomainLabels[entry.procedureDomain];
    return entry.text.toLowerCase().contains(query) ||
        (entry.subject?.toLowerCase().contains(query) ?? false) ||
        (entry.scope?.toLowerCase().contains(query) ?? false) ||
        (entry.procedureKey?.toLowerCase().contains(query) ?? false) ||
        (domainLabel?.toLowerCase().contains(query) ?? false) ||
        entry.aliases.any((alias) => alias.toLowerCase().contains(query));
  }
}

class _MemorySettingsPanel extends StatelessWidget {
  const _MemorySettingsPanel({
    required this.expanded,
    required this.automatic,
    required this.useMemory,
    required this.canManage,
    required this.onToggle,
    required this.onAutomaticChanged,
    required this.onUseMemoryChanged,
  });

  final bool expanded;
  final bool automatic;
  final bool useMemory;
  final bool canManage;
  final VoidCallback onToggle;
  final ValueChanged<bool> onAutomaticChanged;
  final ValueChanged<bool> onUseMemoryChanged;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 200);
    final statusSummary =
        '${automatic ? '自动整理已开' : '自动整理已关'} · ${useMemory ? '回答时使用' : '回答时暂停'}';

    return EditorialPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            toggled: expanded,
            hint: expanded ? '收起记忆设置' : '展开记忆设置',
            child: InkWell(
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 19,
                        color: palette.accentInk,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '记忆设置',
                              style: TextStyle(
                                color: palette.ink,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              statusSummary,
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 12,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: duration,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Divider(color: palette.border, height: 1),
                      SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        title: const Text('自动整理新记忆'),
                        subtitle: Text(
                          '符合分层条件的记忆会自动写入本机；删除、清空或敏感变更仍会先请你确认。关闭会取消待整理内容和候选，已保存记忆会保留。',
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 12,
                            height: 1.6,
                          ),
                        ),
                        value: automatic,
                        onChanged: canManage ? onAutomaticChanged : null,
                      ),
                      Divider(
                        color: palette.border,
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                      ),
                      SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        title: const Text('回答时使用长期记忆'),
                        value: useMemory,
                        onChanged: canManage ? onUseMemoryChanged : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: palette.background,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: palette.border),
                          ),
                          child: Text(
                            '正文保存在手机的 MEMORY.md。对话时自动携带核心画像、常用流程与相关参考；符合分层条件的更新直接落盘，删除或敏感变更会先请你确认。记忆没有云备份，可通过右上角菜单复制 Markdown 备份。',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 12,
                              height: 1.65,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _PendingProposalCard extends StatelessWidget {
  const _PendingProposalCard({
    required this.proposal,
    required this.canManage,
    required this.onReview,
    required this.onIgnore,
  });

  final Map<String, dynamic> proposal;
  final bool canManage;
  final VoidCallback onReview;
  final VoidCallback onIgnore;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final action = proposal['action'] as String?;
    final destructive = action == 'delete' || action == 'clear';
    final actionLabel = switch (action) {
      'clear' => '清空全部记忆',
      'delete' => '删除记忆',
      'update' => '修改记忆',
      _ => '新增记忆',
    };
    final categoryLabel = memoryCategoryLabels[proposal['category']];
    final text = (proposal['text'] as String? ?? '').trim();
    final sourceText = proposal['source_text'] as String?;
    final threadId = proposal['thread_id'] as String?;
    final sourceTime = proposal['source_time'] as String?;

    return EditorialPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    MemoryBadge(
                      label: actionLabel,
                      destructive: destructive,
                      leadingDot: !destructive,
                    ),
                    if (categoryLabel != null)
                      MemoryBadge(label: categoryLabel, subtle: true),
                  ],
                ),
                if (text.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SelectableText(
                    text,
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 15,
                      height: 1.65,
                    ),
                  ),
                ],
                if (sourceText != null ||
                    threadId != null ||
                    sourceTime != null) ...[
                  const SizedBox(height: 12),
                  MemorySourcePanel(
                    sourceText: sourceText,
                    threadId: threadId,
                    sourceTime: sourceTime,
                    compact: true,
                  ),
                ],
              ],
            ),
          ),
          Divider(color: palette.border, height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton(
                  onPressed: canManage ? onReview : null,
                  child: const Text('查看并确认'),
                ),
                TextButton(
                  onPressed: canManage ? onIgnore : null,
                  child: const Text('忽略候选'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MemoryEntryCard extends StatelessWidget {
  const _MemoryEntryCard({
    super.key,
    required this.entry,
    required this.sourceExpanded,
    required this.onToggleSource,
    required this.onEdit,
    required this.onForget,
  });

  final DeviceMemoryEntry entry;
  final bool sourceExpanded;
  final VoidCallback onToggleSource;
  final VoidCallback? onEdit;
  final VoidCallback? onForget;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final metadata = TextStyle(
      color: palette.muted,
      fontSize: 12,
      height: 1.55,
    );
    final domainLabel = entry.category == 'procedure'
        ? procedureDomainLabels[entry.procedureDomain]
        : null;
    final hasSource =
        entry.sourceText != null ||
        entry.threadId != null ||
        entry.sourceTime != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: EditorialPanel(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      MemoryBadge(
                        label: memoryCategoryLabels[entry.category]!,
                        leadingDot: true,
                      ),
                      if (domainLabel != null)
                        Text('· $domainLabel', style: metadata),
                      if (entry.subject case final subject?)
                        Text('· $subject', style: metadata),
                      if (entry.scope case final scope?)
                        Text('· $scope', style: metadata),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    entry.text,
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 16,
                      height: 1.65,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (entry.eventAt case final occurredAt?) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Icon(
                            Icons.event_outlined,
                            size: 14,
                            color: palette.muted,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '发生于 ${memoryDateLabel(occurredAt)}',
                            style: metadata,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                  ],
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Icon(
                          Icons.history_rounded,
                          size: 14,
                          color: palette.muted,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '更新于 ${memoryDateLabel(entry.updatedAt)} · 第 ${entry.version} 版',
                          style: metadata,
                        ),
                      ),
                    ],
                  ),
                  if (hasSource) ...[
                    const SizedBox(height: 14),
                    MemorySourceDisclosure(
                      expanded: sourceExpanded,
                      onToggle: onToggleSource,
                      sourceText: entry.sourceText,
                      threadId: entry.threadId,
                      sourceTime: entry.sourceTime,
                    ),
                  ],
                ],
              ),
            ),
            Divider(color: palette.border, height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Wrap(
                spacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text('编辑'),
                  ),
                  TextButton.icon(
                    onPressed: onForget,
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 17),
                    label: const Text('忘记'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
