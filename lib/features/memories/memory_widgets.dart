import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../conversations/chat_record_widgets.dart';

String memoryDateLabel(String? value) {
  if (value == null) return '时间未记录';
  final date = DateTime.tryParse(value);
  if (date == null) return '时间未记录';
  final local = date.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}.${two(local.month)}.${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

class MemoryNotice extends StatelessWidget {
  const MemoryNotice({super.key, required this.message, this.error = false});
  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final palette = RecordPalette(context);
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: error ? colors.errorContainer : palette.blush,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            error ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            size: 18,
            color: error ? colors.onErrorContainer : palette.accent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: error ? colors.onErrorContainer : palette.ink,
                height: 1.6,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class MemoryLoading extends StatelessWidget {
  const MemoryLoading({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(30),
    child: Center(
      child: Semantics(
        label: '正在加载记忆',
        child: const SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    ),
  );
}

class MemoryBadge extends StatelessWidget {
  const MemoryBadge({
    super.key,
    required this.label,
    this.destructive = false,
    this.subtle = false,
    this.leadingDot = false,
  });

  final String label;
  final bool destructive;
  final bool subtle;
  final bool leadingDot;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final colors = Theme.of(context).colorScheme;
    final background = destructive
        ? colors.errorContainer
        : (subtle ? palette.background : palette.blush);
    final foreground = destructive
        ? colors.onErrorContainer
        : (subtle ? palette.muted : palette.ink);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: subtle ? Border.all(color: palette.border) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: destructive ? colors.error : palette.accentInk,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: foreground,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class MemoryFilterChip extends StatelessWidget {
  const MemoryFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.subtle = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool subtle;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final background = selected
        ? (subtle ? palette.blush : palette.ink)
        : palette.surface;
    final foreground = selected
        ? (subtle ? palette.ink : palette.background)
        : palette.ink;
    final borderColor = selected
        ? (subtle ? palette.ink : palette.ink)
        : palette.border;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MemorySourceDisclosure extends StatelessWidget {
  const MemorySourceDisclosure({
    super.key,
    required this.expanded,
    required this.onToggle,
    this.sourceText,
    this.threadId,
    this.sourceTime,
  });

  final bool expanded;
  final VoidCallback onToggle;
  final String? sourceText;
  final String? threadId;
  final String? sourceTime;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 200);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          toggled: expanded,
          hint: expanded ? '收起记忆来源详情' : '展开记忆来源详情',
          child: Material(
            color: expanded ? palette.blush : palette.background,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: palette.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.format_quote_rounded,
                        size: 17,
                        color: expanded ? palette.ink : palette.accentInk,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '查看来源',
                          style: TextStyle(
                            color: palette.ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            height: 1.4,
                          ),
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
                          color: expanded ? palette.ink : palette.muted,
                        ),
                      ),
                    ],
                  ),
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
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: MemorySourcePanel(
                    sourceText: sourceText,
                    threadId: threadId,
                    sourceTime: sourceTime,
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class MemorySourcePanel extends StatelessWidget {
  const MemorySourcePanel({
    super.key,
    this.sourceText,
    this.threadId,
    this.sourceTime,
    this.compact = false,
  });

  final String? sourceText;
  final String? threadId;
  final String? sourceTime;
  final bool compact;

  Future<void> _copy(BuildContext context, String value, String notice) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(notice)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final text = sourceText?.trim();
    final hasText = text != null && text.isNotEmpty;
    final thread = threadId?.trim();
    final hasThread = thread != null && thread.isNotEmpty;
    final hasTime = sourceTime != null && sourceTime!.trim().isNotEmpty;
    final metaStyle = TextStyle(
      color: palette.muted,
      fontSize: 12,
      height: 1.55,
    );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        14,
        (hasText && !compact) ? 6 : 12,
        compact ? 14 : 6,
        (hasThread && !compact) ? 6 : 12,
      ),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasText) ...[
            Row(
              children: [
                Icon(
                  Icons.format_quote_rounded,
                  size: 15,
                  color: palette.accentInk,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '原话摘录',
                    style: TextStyle(
                      color: palette.accentInk,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                if (!compact)
                  IconButton(
                    tooltip: '复制来源原话',
                    onPressed: () => _copy(context, text, '已复制来源原话'),
                    icon: Icon(
                      Icons.copy_outlined,
                      size: 16,
                      color: palette.muted,
                    ),
                  ),
              ],
            ),
            SizedBox(height: compact ? 8 : 6),
            Padding(
              padding: EdgeInsets.only(right: compact ? 0 : 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: palette.accentInk, width: 2.5),
                  ),
                ),
                child: SelectableText(
                  text,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 14,
                    height: 1.7,
                  ),
                ),
              ),
            ),
          ] else ...[
            Padding(
              padding: EdgeInsets.only(right: compact ? 0 : 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.bookmark_border_rounded,
                        size: 15,
                        color: palette.accentInk,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '记录来源',
                          style: TextStyle(
                            color: palette.accentInk,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '由互动记录自动生成',
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 13,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (hasTime || hasThread) ...[
            Padding(
              padding: EdgeInsets.only(
                top: 12,
                bottom: 10,
                right: compact ? 0 : 8,
              ),
              child: Divider(color: palette.border, height: 1),
            ),
            if (hasTime)
              Padding(
                padding: EdgeInsets.only(right: compact ? 0 : 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Icon(
                        Icons.schedule_outlined,
                        size: 14,
                        color: palette.muted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '来源时间：${memoryDateLabel(sourceTime)}',
                        style: metaStyle,
                      ),
                    ),
                  ],
                ),
              ),
            if (hasThread) ...[
              if (hasTime) const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: compact ? 0 : 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Icon(
                              Icons.forum_outlined,
                              size: 14,
                              color: palette.muted,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: SelectableText(
                              '来源对话：$thread',
                              style: metaStyle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!compact)
                    IconButton(
                      tooltip: '复制对话编号',
                      onPressed: () => _copy(context, thread, '已复制对话编号'),
                      icon: Icon(
                        Icons.copy_outlined,
                        size: 16,
                        color: palette.muted,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}
