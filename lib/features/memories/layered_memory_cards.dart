import 'package:flutter/material.dart';

import '../../core/api/layered_memory_models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/editorial_widgets.dart';
import 'layered_memory_sheets.dart';
import 'memory_widgets.dart';

const _w500 = FontWeight.w500, _w600 = FontWeight.w600;
bool _has(String? v) => v != null && v.trim().isNotEmpty;
String _map(Map<String, String> m, String k) => m[k] ?? k.trim();
String _domain(String k) => _map(layeredMemoryProcedureDomainLabels, k);
String _dt(DateTime? d) => memoryDateLabel(d?.toIso8601String());
TextStyle _ts(Color c, double sz, {FontWeight? w, double? h}) =>
    TextStyle(color: c, fontSize: sz, fontWeight: w, height: h);
ButtonStyle _btn([Color? c]) =>
    TextButton.styleFrom(foregroundColor: c, minimumSize: const Size(48, 48));

Widget _col(double gap, List<Widget> c) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  spacing: gap,
  children: c,
);

Widget _wrap(double sp, double run, List<Widget> c, {bool spread = false}) {
  final w = Wrap(
    alignment: spread ? WrapAlignment.spaceBetween : WrapAlignment.start,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: sp,
    runSpacing: run,
    children: c,
  );
  return spread ? SizedBox(width: double.infinity, child: w) : w;
}

class LayeredArchitecturePanel extends StatelessWidget {
  const LayeredArchitecturePanel({
    super.key,
    required this.summary,
    required this.selectedLayer,
    required this.onSelectLayer,
  });

  final LayeredMemorySummary? summary;
  final String? selectedLayer;
  final ValueChanged<String?> onSelectLayer;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette(context);
    return EditorialPanel(
      padding: EdgeInsets.zero,
      child: _col(0, [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: _col(6, [
            const EditorialEyebrow('FIVE-LAYER ARCHITECTURE'),
            _wrap(8, 4, spread: true, [
              Text('五层记忆结构', style: _ts(p.ink, 16, w: _w500)),
              if (selectedLayer != null)
                TextButton(
                  style: _btn(),
                  onPressed: () => onSelectLayer(null),
                  child: const Text('查看全部'),
                ),
            ]),
          ]),
        ),
        for (final layer in LayeredMemoryLayer.values) ...[
          Divider(color: p.border, height: 1),
          _layerRow(p, layer),
        ],
      ]),
    );
  }

  Widget _layerRow(AppPalette p, LayeredMemoryLayer layer) {
    final sel = selectedLayer == layer.key;
    final stat = summary?.statForLayer(layer.key);
    final active = stat?.activeCount ?? 0;
    final pending = stat?.pendingConfirmationCount ?? 0;
    final bar = sel ? p.accentInk : Colors.transparent;
    final accent = sel ? p.ink : p.accentInk;
    final ic = layeredMemoryLayerIcon(layer);
    final labelStyle = _ts(p.ink, 14, w: _w500, h: 1.4);
    final countStyle = _ts(sel ? p.ink : p.muted, 12, w: sel ? _w600 : _w500);
    final fg = sel ? p.background : p.accentInk;
    final codeStyle = _ts(fg, 11, w: _w600, h: 1.2);
    final code = Container(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 2),
      decoration: BoxDecoration(
        color: sel ? p.ink : p.background,
        borderRadius: BorderRadius.circular(5),
        border: sel ? null : Border.all(color: p.border),
      ),
      child: Text(layer.code, style: codeStyle),
    );
    final right = _wrap(6, 4, [
      if (pending > 0)
        MemoryBadge(label: '待启用 $pending', leadingDot: true, subtle: sel),
      Text('$active 条', style: countStyle),
    ]);
    return Semantics(
      button: true,
      selected: sel,
      child: Material(
        color: sel ? p.blush : Colors.transparent,
        child: InkWell(
          onTap: () => onSelectLayer(sel ? null : layer.key),
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.fromLTRB(13, 12, 16, 12),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: bar, width: 3)),
            ),
            child: _col(5, [
              _wrap(8, 6, spread: true, [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    code,
                    Icon(ic, size: 18, color: accent),
                    Flexible(child: Text(layer.label, style: labelStyle)),
                  ],
                ),
                right,
              ]),
              Text(layer.description, style: _ts(p.muted, 12, h: 1.55)),
            ]),
          ),
        ),
      ),
    );
  }
}

class PendingProceduresPanel extends StatelessWidget {
  const PendingProceduresPanel({
    super.key,
    required this.items,
    required this.busy,
    required this.onApprove,
    required this.onForget,
  });

  final List<LayeredMemoryItem> items;
  final bool busy;
  final ValueChanged<LayeredMemoryItem> onApprove, onForget;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final p = AppPalette(context);
    final err = Theme.of(context).colorScheme.error;
    return _col(12, [
      _col(6, [
        const EditorialEyebrow('PENDING PROCEDURES'),
        _wrap(10, 6, [
          Text('待启用流程', style: _ts(p.ink, 17, w: _w500)),
          MemoryBadge(label: '${items.length} 项待确认', leadingDot: true),
        ]),
      ]),
      for (final item in items)
        EditorialPanel(
          padding: const EdgeInsets.all(16),
          child: _col(10, [
            if (_has(item.procedureDomain) || _has(item.procedureKey))
              _wrap(8, 6, [
                if (_has(item.procedureDomain))
                  MemoryBadge(label: _domain(item.procedureDomain!)),
                if (_has(item.procedureKey))
                  MemoryBadge(label: item.procedureKey!.trim(), subtle: true),
              ]),
            SelectableText(item.text, style: _ts(p.ink, 15, h: 1.7)),
            if (_has(item.evidence))
              MemorySourcePanel(sourceText: item.evidence, compact: true),
            _wrap(10, 8, [
              FilledButton.icon(
                onPressed: busy ? null : () => onApprove(item),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('启用规则'),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: err),
                onPressed: busy ? null : () => onForget(item),
                child: const Text('忽略遗忘'),
              ),
            ]),
          ]),
        ),
    ]);
  }
}

class LayeredMemoryCard extends StatelessWidget {
  const LayeredMemoryCard({
    super.key,
    required this.item,
    required this.sourceExpanded,
    required this.busy,
    required this.onToggleSource,
    required this.onToggleEnabled,
    required this.onShowLineage,
    required this.onEdit,
    required this.onForget,
  });

  final LayeredMemoryItem item;
  final bool sourceExpanded, busy;
  final VoidCallback onToggleSource;
  final ValueChanged<bool>? onToggleEnabled;
  final VoidCallback? onShowLineage, onEdit, onForget;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette(context);
    final err = Theme.of(context).colorScheme.error;
    final metaStyle = _ts(p.muted, 12, h: 1.55);
    final m = item;
    final badges = _badges(m);
    final meta = [
      layeredMemoryItemTimeLabel(m),
      _map(layeredMemoryAttributionLabels, m.attribution),
      if (m.reinforcementCount > 1) '强化 ${m.reinforcementCount} 次',
    ];
    final range = '有效区间：${_dt(m.validFrom)} — ${_dt(m.validTo)}';
    final lin = onShowLineage, ed = onEdit, del = onForget;
    final actions = [
      if (lin != null) _act(Icons.history_rounded, '版本脉络', lin),
      if (ed != null) _act(Icons.edit_outlined, '编辑', ed),
      if (del != null) _act(Icons.delete_outline_rounded, '遗忘', del, err),
    ];

    return EditorialPanel(
      padding: const EdgeInsets.all(18),
      child: _col(10, [
        if (badges.isNotEmpty) _wrap(8, 8, badges),
        if (m.layer == 'procedural' && m.isActive && onToggleEnabled != null)
          _toggleRow(p),
        SelectableText(m.text, style: _ts(p.ink, 15, h: 1.7)),
        if (m.aliases.isNotEmpty)
          Text('别名：${m.aliases.join('、')}', style: _ts(p.muted, 13, h: 1.55)),
        if (m.isSuperseded) Text(range, style: metaStyle),
        _wrap(6, 4, [
          for (var i = 0; i < meta.length; i++)
            Text(i == 0 ? meta[i] : '· ${meta[i]}', style: metaStyle),
        ]),
        if (_has(m.evidence) || _has(m.sourceThreadId))
          MemorySourceDisclosure(
            expanded: sourceExpanded,
            onToggle: onToggleSource,
            sourceText: m.evidence,
            threadId: m.sourceThreadId,
            sourceTime: m.ingestedAt.toIso8601String(),
          ),
        if (actions.isNotEmpty) _wrap(4, 4, actions),
      ]),
    );
  }

  List<Widget> _badges(LayeredMemoryItem m) {
    final cat = _map(layeredMemoryCategoryLabels, m.category);
    final fk = m.factKey, t = m.topic, d = m.procedureDomain;
    final st = m.intentStatus;
    return [
      if (_has(cat)) MemoryBadge(label: cat),
      for (final text in [
        if (_has(m.scope) && m.scope != 'global')
          layeredMemoryScopeLabel(m.scope),
        if (_has(m.subject)) m.subject!.trim(),
        if (_has(fk)) _map(layeredMemoryFactKeyLabels, fk!),
        if (_has(t)) _map(layeredMemoryTopicLabels, t!),
        if (_has(d)) _domain(d!),
      ])
        MemoryBadge(label: text, subtle: true),
      if (_has(st) && st != 'none')
        MemoryBadge(
          label: _map(layeredMemoryIntentStatusLabels, st),
          leadingDot: st == 'active' || st == 'planned',
        ),
      if (m.isSuperseded) const MemoryBadge(label: '历史版本', subtle: true),
    ];
  }

  Widget _toggleRow(AppPalette p) {
    final on = item.enabled;
    final st = _ts(on ? p.ink : p.muted, 13, w: _w500);
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
      decoration: BoxDecoration(
        color: p.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Expanded(child: Text(on ? '已启用' : '已停用', style: st)),
          Switch.adaptive(value: on, onChanged: busy ? null : onToggleEnabled),
        ],
      ),
    );
  }

  Widget _act(IconData ic, String text, VoidCallback fn, [Color? c]) =>
      TextButton.icon(
        style: _btn(c),
        onPressed: busy ? null : fn,
        icon: Icon(ic, size: 17),
        label: Text(text),
      );
}
