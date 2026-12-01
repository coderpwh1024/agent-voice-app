import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_models.dart';
import '../../core/config/app_config.dart';
import '../memories/layered_memories_page.dart';
import '../videos/video_studio_page.dart';
import 'chat_record_widgets.dart';
import 'chat_records_page.dart';

class PersonalLibraryPage extends StatelessWidget {
  const PersonalLibraryPage({
    super.key,
    required this.config,
    required this.agents,
    required this.initialAgentId,
    this.api,
  });

  final AppConfig config;
  final List<AgentCapability> agents;
  final String initialAgentId;
  final AgentApiClient? api;

  Future<void> _openRecords(BuildContext context) async {
    final thread = await Navigator.of(context).push<ThreadSummary>(
      MaterialPageRoute(
        builder: (_) => ChatRecordsPage(
          config: config,
          agents: agents,
          initialAgentId: initialAgentId,
          api: api,
        ),
      ),
    );
    if (context.mounted && thread != null) Navigator.of(context).pop(thread);
  }

  @override
  Widget build(BuildContext context) {
    final palette = RecordPalette(context);
    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        title: const Text('记忆与对话'),
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: RecordLayout(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          children: [
            const RecordHero(
              eyebrow: 'YOUR PERSONAL COLLECTION',
              title: '关于你的，都在这里。',
              description: '有些话值得回看，有些小事值得记住。',
              icon: Icons.collections_bookmark_outlined,
            ),
            const SizedBox(height: 28),
            Text(
              '把日常，变成珍藏',
              style: TextStyle(
                color: palette.ink,
                fontSize: 17,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 14),
            _CollectionCard(
              title: '长期记忆',
              eyebrow: 'CLOUD MEMORY · L1–L5',
              description: '查看云端五层长期记忆，涵盖核心画像、人物与项目、情景经历、操作流程与主题摘要。',
              tag: '云端同步 · 五层分层记忆',
              icon: Icons.bookmark_border_rounded,
              color: palette.blush,
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => LayeredMemoriesPage(config: config, api: api),
                ),
              ),
            ),
            const SizedBox(height: 16),
            _CollectionCard(
              title: '历史对话',
              eyebrow: 'CONVERSATIONS',
              description: '按日期回看聊过的内容。\n找到熟悉的话题，继续聊下去。',
              tag: '最近 30 天 · 所有助手',
              icon: Icons.auto_stories_outlined,
              color: palette.blush,
              onTap: () => _openRecords(context),
            ),
            const SizedBox(height: 16),
            _CollectionCard(
              title: '视频工作室',
              eyebrow: 'MOTION STUDIO',
              description: '把文字中的灵感，变成流动的画面。\n创作影片，收藏属于你的每一帧。',
              tag: '文字成片 · 我的作品',
              icon: Icons.movie_creation_outlined,
              color: palette.blush,
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => VideoStudioPage(config: config),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              '记忆是从聊天中提炼的信息，对话是原本的聊天记录。整理记忆不会删除历史对话。',
              style: TextStyle(color: palette.muted, fontSize: 12, height: 1.8),
            ),
          ],
        ),
      ),
    );
  }
}

class _CollectionCard extends StatelessWidget {
  const _CollectionCard({
    required this.title,
    this.eyebrow,
    required this.description,
    this.tag,
    required this.icon,
    required this.color,
    required this.onTap,
  });
  final String title;
  final String? eyebrow;
  final String description;
  final String? tag;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = RecordPalette(context);
    return Material(
      color: palette.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: palette.border),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(icon, color: palette.accent, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (eyebrow case final label?) ...[
                          Text(
                            label,
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 10,
                              letterSpacing: 1.6,
                            ),
                          ),
                          const SizedBox(height: 5),
                        ],
                        Text(
                          title,
                          style: TextStyle(
                            fontFamily: 'StudioSerif',
                            color: palette.ink,
                            fontWeight: FontWeight.w400,
                            fontSize: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward_rounded,
                    color: palette.accent,
                    size: 20,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                description,
                style: TextStyle(color: palette.muted, height: 1.7),
              ),
              if (tag case final label?) ...[
                const SizedBox(height: 16),
                RecordTag(label: label),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
