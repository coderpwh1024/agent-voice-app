import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/layered_memory_models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/editorial_widgets.dart';
import 'memory_widgets.dart';

final RegExp _scopePattern = RegExp(r'^[a-zA-Z0-9:_-]+$');
final RegExp _procedureKeyPattern = RegExp(r'^[a-z][a-z0-9_]{0,63}$');

IconData layeredMemoryLayerIcon(LayeredMemoryLayer layer) => switch (layer) {
  LayeredMemoryLayer.coreProfile => Icons.person_outline_rounded,
  LayeredMemoryLayer.semanticEntity => Icons.hub_outlined,
  LayeredMemoryLayer.episodic => Icons.event_note_outlined,
  LayeredMemoryLayer.procedural => Icons.rule_folder_outlined,
  LayeredMemoryLayer.digest => Icons.summarize_outlined,
};

String layeredMemoryScopeLabel(String scope) => switch (scope) {
  'global' => '全局',
  'personal' => '个人',
  'work' => '工作',
  _ => scope,
};

String layeredMemoryItemTimeLabel(LayeredMemoryItem item) {
  if (item.layer == 'episodic' && item.eventAt != null) {
    return '发生于 ${memoryDateLabel(item.eventAt!.toIso8601String())}';
  }
  return '更新于 ${memoryDateLabel(item.updatedAt.toIso8601String())}';
}

Future<bool> showLayeredMemoryConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确认',
  bool destructive = false,
}) async {
  return await showDialog<bool>(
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
              child: Text(confirmLabel),
            ),
          ],
        ),
      ) ??
      false;
}

Future<LayeredMemoryDraft?> showCreateLayeredMemoryDialog(
  BuildContext context, {
  LayeredMemoryLayer? initialLayer,
  List<String> existingScopes = const <String>[],
}) {
  return showDialog<LayeredMemoryDraft>(
    context: context,
    builder: (context) => _CreateLayeredMemoryDialog(
      initialLayer: initialLayer,
      existingScopes: existingScopes,
    ),
  );
}

class _CreateLayeredMemoryDialog extends StatefulWidget {
  const _CreateLayeredMemoryDialog({
    required this.initialLayer,
    required this.existingScopes,
  });

  final LayeredMemoryLayer? initialLayer;
  final List<String> existingScopes;

  @override
  State<_CreateLayeredMemoryDialog> createState() =>
      _CreateLayeredMemoryDialogState();
}

class _CreateLayeredMemoryDialogState
    extends State<_CreateLayeredMemoryDialog> {
  static const _creatableLayers = <LayeredMemoryLayer>[
    LayeredMemoryLayer.coreProfile,
    LayeredMemoryLayer.semanticEntity,
    LayeredMemoryLayer.episodic,
    LayeredMemoryLayer.procedural,
  ];
  static const _imageReviewTemplateText = '生成图片前先给我看画面方案，明确要求直接生成时再提交。';

  late LayeredMemoryLayer _selectedLayer;
  late String _selectedCategory;
  String? _selectedFactKey;
  String? _selectedTopic;
  String _selectedProcedureDomain = 'general';
  String _selectedIntentStatus = 'none';
  final _textController = TextEditingController();
  final _scopeController = TextEditingController(text: 'global');
  final _subjectController = TextEditingController();
  final _aliasesController = TextEditingController();
  final _procedureKeyController = TextEditingController();
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _selectedLayer =
        widget.initialLayer != null &&
            _creatableLayers.contains(widget.initialLayer)
        ? widget.initialLayer!
        : LayeredMemoryLayer.coreProfile;
    _selectedCategory = _selectedLayer.defaultCategory;
  }

  @override
  void dispose() {
    _textController.dispose();
    _scopeController.dispose();
    _subjectController.dispose();
    _aliasesController.dispose();
    _procedureKeyController.dispose();
    super.dispose();
  }

  void _selectLayer(LayeredMemoryLayer layer) {
    _selectedLayer = layer;
    _selectedCategory = layer.defaultCategory;
    _selectedFactKey = null;
    _selectedTopic = null;
    _selectedIntentStatus = 'none';
    _errorText = null;
  }

  void _submit() {
    final text = _textController.text.trim();
    final scope = _scopeController.text.trim().isEmpty
        ? 'global'
        : _scopeController.text.trim();
    final subject = _subjectController.text.trim();
    final procKey = _procedureKeyController.text.trim();
    final isCoreOrEntity =
        _selectedLayer == LayeredMemoryLayer.coreProfile ||
        _selectedLayer == LayeredMemoryLayer.semanticEntity;
    final isEntity = _selectedLayer == LayeredMemoryLayer.semanticEntity;
    final isEpisodic = _selectedLayer == LayeredMemoryLayer.episodic;
    final isProcedural = _selectedLayer == LayeredMemoryLayer.procedural;

    if (text.isEmpty) {
      setState(() => _errorText = '请输入记忆内容');
      return;
    }
    if (text.runes.length > 2000) {
      setState(() => _errorText = '记忆内容不能超过 2000 字');
      return;
    }
    if (!_scopePattern.hasMatch(scope) || scope.length > 64) {
      setState(() => _errorText = '作用域仅支持字母、数字、冒号、下划线和短横线（如 global、work）');
      return;
    }
    if (isProcedural &&
        (procKey.isEmpty || !_procedureKeyPattern.hasMatch(procKey))) {
      setState(
        () => _errorText = '流程键须以小写字母开头，仅含小写字母、数字和下划线（如 image_review_first）',
      );
      return;
    }
    final aliases = _aliasesController.text
        .split(RegExp(r'[,，、\n]'))
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .take(8)
        .toList(growable: false);
    Navigator.pop(
      context,
      LayeredMemoryDraft(
        layer: _selectedLayer.key,
        category: _selectedCategory,
        scope: scope,
        text: text,
        subject: isEntity && subject.isNotEmpty ? subject : null,
        aliases: isEntity ? aliases : const <String>[],
        factKey: isCoreOrEntity ? _selectedFactKey : null,
        topic: isEpisodic ? _selectedTopic : null,
        procedureKey: isProcedural ? procKey : null,
        procedureDomain: isProcedural ? _selectedProcedureDomain : null,
        enabled: true,
        requiresConfirmation: false,
        intentStatus: isEpisodic ? _selectedIntentStatus : 'none',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final textLength = _textController.text.trim().runes.length;
    final isCoreOrEntity =
        _selectedLayer == LayeredMemoryLayer.coreProfile ||
        _selectedLayer == LayeredMemoryLayer.semanticEntity;
    final isEntity = _selectedLayer == LayeredMemoryLayer.semanticEntity;
    final isEpisodic = _selectedLayer == LayeredMemoryLayer.episodic;
    final isProcedural = _selectedLayer == LayeredMemoryLayer.procedural;

    return AlertDialog(
      title: const Text('新增云端记忆'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '记忆将保存在云端五层结构中，自动参与跨会话与跨设备召回。L5 主题摘要由系统根据情景经历自动归纳生成。',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 12,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<LayeredMemoryLayer>(
                initialValue: _selectedLayer,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '所属层级'),
                items: _creatableLayers
                    .map(
                      (layer) => DropdownMenuItem(
                        value: layer,
                        child: Text('${layer.code} · ${layer.label}'),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _selectLayer(value));
                },
              ),
              const SizedBox(height: 6),
              Text(
                _selectedLayer.description,
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              if (_selectedLayer.allowedCategories.length > 1) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _selectedCategory,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '分类'),
                  items: _selectedLayer.allowedCategories
                      .map(
                        (cat) => DropdownMenuItem(
                          value: cat,
                          child: Text(layeredMemoryCategoryLabels[cat] ?? cat),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _selectedCategory = value);
                  },
                ),
              ],
              if (isProcedural) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _selectedProcedureDomain,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '适用域'),
                  items: layeredMemoryProcedureDomainLabels.entries
                      .map(
                        (entry) => DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _selectedProcedureDomain = value);
                  },
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _procedureKeyController,
                  decoration: const InputDecoration(
                    labelText: '流程键',
                    hintText: '例如 image_review_first',
                  ),
                  onChanged: (_) => setState(() => _errorText = null),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _selectedProcedureDomain = 'image';
                        _procedureKeyController.text = 'image_review_first';
                        _textController.text = _imageReviewTemplateText;
                        _errorText = null;
                      });
                    },
                    icon: const Icon(Icons.rule_folder_outlined, size: 17),
                    label: const Text('填入“生图前先看方案”模板'),
                  ),
                ),
              ],
              if (isEntity) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _subjectController,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: '主体（选填）',
                    hintText: '人名或项目名，如 星光平台、老王',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _aliasesController,
                  decoration: const InputDecoration(
                    labelText: '别名（选填，逗号分隔）',
                    hintText: '例如 王工, 老王头',
                  ),
                ),
              ],
              if (isCoreOrEntity) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<String?>(
                  initialValue: _selectedFactKey,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '事实属性（选填）'),
                  items: <DropdownMenuItem<String?>>[
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('不指定'),
                    ),
                    ...layeredMemoryFactKeyLabels.entries.map(
                      (entry) => DropdownMenuItem<String?>(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _selectedFactKey = value),
                ),
              ],
              if (isEpisodic) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<String?>(
                  initialValue: _selectedTopic,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '主题（选填）'),
                  items: <DropdownMenuItem<String?>>[
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('不指定'),
                    ),
                    ...layeredMemoryTopicLabels.entries.map(
                      (entry) => DropdownMenuItem<String?>(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                    ),
                  ],
                  onChanged: (value) => setState(() => _selectedTopic = value),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _selectedIntentStatus,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '状态'),
                  items: layeredMemoryIntentStatusLabels.entries
                      .map(
                        (entry) => DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _selectedIntentStatus = value);
                  },
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _scopeController,
                maxLength: 64,
                decoration: InputDecoration(
                  labelText: '作用域',
                  hintText: widget.existingScopes.isEmpty
                      ? 'global / personal / work'
                      : widget.existingScopes.take(3).join(' / '),
                ),
                onChanged: (_) => setState(() => _errorText = null),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _textController,
                minLines: 3,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: '记忆正文',
                  hintText: '写一句清晰、简明、长期有用的事实或规则',
                  helperText: '$textLength / 2000 字',
                ),
                onChanged: (_) => setState(() => _errorText = null),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 10),
                MemoryNotice(message: _errorText!, error: true),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存至云端')),
      ],
    );
  }
}

Future<LayeredMemoryPatch?> showEditLayeredMemoryDialog(
  BuildContext context, {
  required LayeredMemoryItem item,
}) {
  return showDialog<LayeredMemoryPatch>(
    context: context,
    builder: (context) => _EditLayeredMemoryDialog(item: item),
  );
}

class _EditLayeredMemoryDialog extends StatefulWidget {
  const _EditLayeredMemoryDialog({required this.item});

  final LayeredMemoryItem item;

  @override
  State<_EditLayeredMemoryDialog> createState() =>
      _EditLayeredMemoryDialogState();
}

class _EditLayeredMemoryDialogState extends State<_EditLayeredMemoryDialog> {
  late final TextEditingController _textController;
  late final TextEditingController _scopeController;
  late final TextEditingController _aliasesController;
  late String _selectedIntentStatus;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.item.text);
    _scopeController = TextEditingController(text: widget.item.scope);
    _aliasesController = TextEditingController(
      text: widget.item.aliases.join(', '),
    );
    _selectedIntentStatus = widget.item.intentStatus;
  }

  @override
  void dispose() {
    _textController.dispose();
    _scopeController.dispose();
    _aliasesController.dispose();
    super.dispose();
  }

  void _submit() {
    final item = widget.item;
    final text = _textController.text.trim();
    final scope = _scopeController.text.trim();
    if (text.isEmpty) {
      setState(() => _errorText = '记忆内容不能为空');
      return;
    }
    if (text.runes.length > 2000) {
      setState(() => _errorText = '记忆内容不能超过 2000 字');
      return;
    }
    if (scope.isEmpty || !_scopePattern.hasMatch(scope) || scope.length > 64) {
      setState(() => _errorText = '作用域仅支持字母、数字、冒号、下划线和短横线');
      return;
    }
    final aliases = _aliasesController.text
        .split(RegExp(r'[,，、\n]'))
        .map((entry) => entry.trim())
        .where((entry) => entry.isNotEmpty)
        .take(8)
        .toList(growable: false);

    Navigator.pop(
      context,
      LayeredMemoryPatch(
        text: text != item.text ? text : null,
        scope: scope != item.scope ? scope : null,
        aliases: item.layer == 'semantic_entity' ? aliases : null,
        intentStatus:
            item.layer == 'episodic' &&
                _selectedIntentStatus != item.intentStatus
            ? _selectedIntentStatus
            : null,
        expectedRevision: item.revision,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final item = widget.item;
    final textLength = _textController.text.trim().runes.length;
    final layerMeta = item.layerMeta;

    return AlertDialog(
      title: const Text('编辑记忆'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (layerMeta != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    MemoryBadge(
                      label: '${layerMeta.code} · ${layerMeta.label}',
                      leadingDot: true,
                    ),
                    MemoryBadge(label: '版本 v${item.revision}', subtle: true),
                  ],
                ),
              const SizedBox(height: 16),
              TextField(
                controller: _textController,
                minLines: 3,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: '记忆正文',
                  helperText: '$textLength / 2000 字',
                ),
                onChanged: (_) => setState(() => _errorText = null),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _scopeController,
                maxLength: 64,
                decoration: const InputDecoration(
                  labelText: '作用域',
                  hintText: 'global / personal / work',
                ),
                onChanged: (_) => setState(() => _errorText = null),
              ),
              if (item.layer == 'semantic_entity') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _aliasesController,
                  decoration: const InputDecoration(
                    labelText: '别名（逗号分隔）',
                    hintText: '可选',
                  ),
                ),
              ],
              if (item.layer == 'episodic') ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _selectedIntentStatus,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '状态'),
                  items: layeredMemoryIntentStatusLabels.entries
                      .map(
                        (entry) => DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _selectedIntentStatus = value);
                  },
                ),
              ],
              const SizedBox(height: 8),
              Text(
                '保存时会核对当前版本号（v${item.revision}），避免覆盖其他设备的新修改。',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 10),
                MemoryNotice(message: _errorText!, error: true),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存修改')),
      ],
    );
  }
}

Future<void> showLayeredMemoryLineageSheet(
  BuildContext context, {
  required AgentApiClient api,
  required LayeredMemoryItem item,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _LineageSheet(api: api, item: item),
  );
}

class _LineageSheet extends StatefulWidget {
  const _LineageSheet({required this.api, required this.item});

  final AgentApiClient api;
  final LayeredMemoryItem item;

  @override
  State<_LineageSheet> createState() => _LineageSheetState();
}

class _LineageSheetState extends State<_LineageSheet> {
  LayeredMemoryLineage? _lineage;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.api.layeredMemoryLineage(widget.item.id);
      if (!mounted) return;
      setState(() {
        _lineage = result;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '读取版本脉络失败，请稍后重试。';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;
    final layerMeta = widget.item.layerMeta;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: EditorialLayout(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const EditorialEyebrow('VERSION LINEAGE'),
                        const SizedBox(height: 6),
                        Text(
                          '版本演进脉络',
                          style: TextStyle(
                            color: palette.ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭版本脉络',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              if (layerMeta != null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    MemoryBadge(
                      label: '${layerMeta.code} · ${layerMeta.label}',
                      subtle: true,
                    ),
                    if (widget.item.subject != null)
                      MemoryBadge(label: widget.item.subject!, subtle: true),
                    if (widget.item.factKey != null)
                      MemoryBadge(
                        label:
                            layeredMemoryFactKeyLabels[widget.item.factKey] ??
                            widget.item.factKey!,
                        subtle: true,
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Divider(color: palette.border, height: 1),
              const SizedBox(height: 16),
              Flexible(
                child: _loading
                    ? const MemoryLoading()
                    : _error != null
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MemoryNotice(message: _error!, error: true),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('重试'),
                          ),
                        ],
                      )
                    : _buildTimeline(context, palette, _lineage!),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimeline(
    BuildContext context,
    AppPalette palette,
    LayeredMemoryLineage lineage,
  ) {
    final items = lineage.history.isNotEmpty
        ? lineage.history
        : <LayeredMemoryItem>[lineage.current];
    return ListView.separated(
      shrinkWrap: true,
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 14),
      itemBuilder: (context, index) {
        final entry = items[index];
        final isCurrent = entry.id == lineage.current.id && entry.isActive;
        final attribution =
            layeredMemoryAttributionLabels[entry.attribution] ??
            entry.attribution;
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isCurrent ? palette.blush : palette.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isCurrent ? palette.accentInk : palette.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  MemoryBadge(
                    label: isCurrent ? '当前生效' : '历史版本 #${index + 1}',
                    leadingDot: isCurrent,
                    subtle: !isCurrent,
                  ),
                  MemoryBadge(label: 'v${entry.revision}', subtle: true),
                  Text(
                    attribution,
                    style: TextStyle(color: palette.muted, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SelectableText(
                entry.text,
                style: TextStyle(color: palette.ink, fontSize: 14, height: 1.7),
              ),
              const SizedBox(height: 10),
              Text(
                entry.validTo != null
                    ? '有效区间：${memoryDateLabel(entry.validFrom.toIso8601String())} — ${memoryDateLabel(entry.validTo!.toIso8601String())}'
                    : '生效自：${memoryDateLabel(entry.validFrom.toIso8601String())}',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              if (entry.evidence != null &&
                  entry.evidence!.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                MemorySourcePanel(
                  sourceText: entry.evidence,
                  threadId: entry.sourceThreadId,
                  sourceTime: entry.ingestedAt.toIso8601String(),
                  compact: true,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
