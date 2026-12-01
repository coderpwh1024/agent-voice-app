/// Cloud five-layer hierarchical memory models matching `/layered-memories`.
library;

enum LayeredMemoryLayer {
  coreProfile(
    key: 'core_profile',
    code: 'L1',
    label: '核心画像',
    englishLabel: 'CORE PROFILE',
    description: '稳定、跨会话生效的个人称呼、交流风格与核心偏好',
    defaultCategory: 'profile',
    allowedCategories: <String>['profile'],
  ),
  semanticEntity(
    key: 'semantic_entity',
    code: 'L2',
    label: '人物与项目',
    englishLabel: 'SEMANTIC ENTITY',
    description: '具体人物、项目进展、别名与关键决策事实',
    defaultCategory: 'project',
    allowedCategories: <String>['person', 'project', 'profile'],
  ),
  episodic(
    key: 'episodic',
    code: 'L3',
    label: '情景经历',
    englishLabel: 'EPISODIC',
    description: '带时间线与主题标记的重要对话事件与计划意图',
    defaultCategory: 'episode',
    allowedCategories: <String>['episode'],
  ),
  procedural(
    key: 'procedural',
    code: 'L4',
    label: '操作流程',
    englishLabel: 'PROCEDURAL',
    description: '经确认后生效的长期协作步骤与操作规范',
    defaultCategory: 'procedure',
    allowedCategories: <String>['procedure'],
  ),
  digest(
    key: 'digest',
    code: 'L5',
    label: '主题摘要',
    englishLabel: 'DIGEST',
    description: '由多条情景经历归并而成的阶段性主题摘要',
    defaultCategory: 'digest',
    allowedCategories: <String>['digest'],
  );

  const LayeredMemoryLayer({
    required this.key,
    required this.code,
    required this.label,
    required this.englishLabel,
    required this.description,
    required this.defaultCategory,
    required this.allowedCategories,
  });

  final String key;
  final String code;
  final String label;
  final String englishLabel;
  final String description;
  final String defaultCategory;
  final List<String> allowedCategories;

  static const List<String> orderedKeys = <String>[
    'core_profile',
    'semantic_entity',
    'episodic',
    'procedural',
    'digest',
  ];

  static LayeredMemoryLayer? fromKey(String? key) {
    for (final value in values) {
      if (value.key == key) return value;
    }
    return null;
  }
}

const Map<String, String> layeredMemoryCategoryLabels = <String, String>{
  'profile': '画像',
  'person': '人物',
  'project': '项目',
  'episode': '经历',
  'procedure': '流程',
  'digest': '摘要',
};

const Map<String, String> layeredMemoryAttributionLabels = <String, String>{
  'user_explicit': '用户明确说明',
  'user_implied': '对话隐含表达',
  'assistant_observed': '助手观察记录',
  'external_tool': '外部工具同步',
  'reflection': '后台反思提炼',
};

const Map<String, String> layeredMemoryFactKeyLabels = <String, String>{
  'preferred_name': '称呼偏好',
  'response_style': '回复风格',
  'home_city': '常驻城市',
  'preference': '个人偏好',
  'status': '当前状态',
  'decision': '关键决定',
};

const Map<String, String> layeredMemoryTopicLabels = <String, String>{
  'image': '图像',
  'video': '视频',
  'email': '邮件',
  'project': '项目',
  'other': '其他',
};

const Map<String, String> layeredMemoryProcedureDomainLabels = <String, String>{
  'image': '图像生成',
  'video': '视频创作',
  'email': '邮件协作',
  'chat': '日常对话',
  'general': '通用规则',
};

const Map<String, String> layeredMemoryIntentStatusLabels = <String, String>{
  'none': '无状态',
  'planned': '计划中',
  'active': '进行中',
  'completed': '已完成',
  'cancelled': '已取消',
};

DateTime? _parseDateTime(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  return DateTime.tryParse(value.trim());
}

List<String> _parseStringList(Object? value) {
  if (value is! List) return const <String>[];
  return value
      .map((item) => item?.toString().trim() ?? '')
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
}

class LayeredMemoryLayerStat {
  const LayeredMemoryLayerStat({
    required this.layer,
    this.activeCount = 0,
    this.inactiveCount = 0,
    this.pendingConfirmationCount = 0,
    this.latestUpdatedAt,
  });

  factory LayeredMemoryLayerStat.fromJson(Map<String, dynamic> json) {
    return LayeredMemoryLayerStat(
      layer: json['layer']?.toString() ?? '',
      activeCount: (json['active_count'] as num?)?.toInt() ?? 0,
      inactiveCount: (json['inactive_count'] as num?)?.toInt() ?? 0,
      pendingConfirmationCount:
          (json['pending_confirmation_count'] as num?)?.toInt() ?? 0,
      latestUpdatedAt: _parseDateTime(json['latest_updated_at']),
    );
  }

  final String layer;
  final int activeCount;
  final int inactiveCount;
  final int pendingConfirmationCount;
  final DateTime? latestUpdatedAt;

  LayeredMemoryLayer? get layerMeta => LayeredMemoryLayer.fromKey(layer);
  int get totalCount => activeCount + inactiveCount;
}

class LayeredMemorySummary {
  const LayeredMemorySummary({
    this.totalActive = 0,
    this.totalInactive = 0,
    this.pendingProcedures = 0,
    this.layers = const <LayeredMemoryLayerStat>[],
    this.scopes = const <String>[],
    this.reflectionEnabled = false,
    this.archiveRecallEnabled = false,
    this.vectorEnabled = false,
  });

  factory LayeredMemorySummary.fromJson(Map<String, dynamic> json) {
    final rawLayers = (json['layers'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .map(
          (item) =>
              LayeredMemoryLayerStat.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
    return LayeredMemorySummary(
      totalActive: (json['total_active'] as num?)?.toInt() ?? 0,
      totalInactive: (json['total_inactive'] as num?)?.toInt() ?? 0,
      pendingProcedures: (json['pending_procedures'] as num?)?.toInt() ?? 0,
      layers: rawLayers,
      scopes: _parseStringList(json['scopes']),
      reflectionEnabled: json['reflection_enabled'] == true,
      archiveRecallEnabled: json['archive_recall_enabled'] == true,
      vectorEnabled: json['vector_enabled'] == true,
    );
  }

  final int totalActive;
  final int totalInactive;
  final int pendingProcedures;
  final List<LayeredMemoryLayerStat> layers;
  final List<String> scopes;
  final bool reflectionEnabled;
  final bool archiveRecallEnabled;
  final bool vectorEnabled;

  LayeredMemoryLayerStat? statForLayer(String layer) {
    for (final stat in layers) {
      if (stat.layer == layer) return stat;
    }
    return null;
  }
}

class LayeredMemoryItem {
  const LayeredMemoryItem({
    required this.id,
    required this.userId,
    required this.layer,
    required this.category,
    required this.scope,
    required this.text,
    this.evidence,
    this.subject,
    this.aliases = const <String>[],
    this.factKey,
    this.topic,
    this.procedureKey,
    this.procedureDomain,
    this.enabled = true,
    this.requiresConfirmation = false,
    this.attribution = 'user_explicit',
    this.confidence = 0.9,
    this.reinforcementCount = 1,
    this.intentStatus = 'none',
    this.taskRef,
    this.sourceThreadId,
    this.sourceTurnId,
    this.eventAt,
    required this.validFrom,
    this.validTo,
    this.supersededBy,
    required this.ingestedAt,
    required this.updatedAt,
    this.revision = 1,
    this.isDeleted = false,
  });

  factory LayeredMemoryItem.fromJson(Map<String, dynamic> json) {
    final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    return LayeredMemoryItem(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? '',
      layer: json['layer']?.toString() ?? '',
      category: json['category']?.toString() ?? '',
      scope: json['scope']?.toString() ?? 'global',
      text: json['text']?.toString() ?? '',
      evidence: json['evidence'] as String?,
      subject: json['subject'] as String?,
      aliases: _parseStringList(json['aliases']),
      factKey: json['fact_key'] as String?,
      topic: json['topic'] as String?,
      procedureKey: json['procedure_key'] as String?,
      procedureDomain: json['procedure_domain'] as String?,
      enabled: json['enabled'] as bool? ?? true,
      requiresConfirmation: json['requires_confirmation'] as bool? ?? false,
      attribution: json['attribution'] as String? ?? 'user_explicit',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.9,
      reinforcementCount: (json['reinforcement_count'] as num?)?.toInt() ?? 1,
      intentStatus: json['intent_status'] as String? ?? 'none',
      taskRef: json['task_ref'] as String?,
      sourceThreadId: json['source_thread_id'] as String?,
      sourceTurnId: json['source_turn_id'] as String?,
      eventAt: _parseDateTime(json['event_at']),
      validFrom: _parseDateTime(json['valid_from']) ?? epoch,
      validTo: _parseDateTime(json['valid_to']),
      supersededBy: json['superseded_by']?.toString(),
      ingestedAt: _parseDateTime(json['ingested_at']) ?? epoch,
      updatedAt: _parseDateTime(json['updated_at']) ?? epoch,
      revision: (json['revision'] as num?)?.toInt() ?? 1,
      isDeleted: json['is_deleted'] == true,
    );
  }

  final String id;
  final String userId;
  final String layer;
  final String category;
  final String scope;
  final String text;
  final String? evidence;
  final String? subject;
  final List<String> aliases;
  final String? factKey;
  final String? topic;
  final String? procedureKey;
  final String? procedureDomain;
  final bool enabled;
  final bool requiresConfirmation;
  final String attribution;
  final double confidence;
  final int reinforcementCount;
  final String intentStatus;
  final String? taskRef;
  final String? sourceThreadId;
  final String? sourceTurnId;
  final DateTime? eventAt;
  final DateTime validFrom;
  final DateTime? validTo;
  final String? supersededBy;
  final DateTime ingestedAt;
  final DateTime updatedAt;
  final int revision;
  final bool isDeleted;

  bool get isActive => !isDeleted && validTo == null;

  bool get isPendingProcedure =>
      layer == 'procedural' && isActive && (!enabled || requiresConfirmation);

  bool get isSuperseded =>
      !isDeleted && validTo != null && supersededBy != null;

  LayeredMemoryLayer? get layerMeta => LayeredMemoryLayer.fromKey(layer);
}

class LayeredMemoryListResult {
  const LayeredMemoryListResult({
    required this.items,
    required this.total,
    this.layerCounts = const <String, int>{},
  });

  factory LayeredMemoryListResult.fromJson(Map<String, dynamic> json) {
    final items = (json['items'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .map(
          (item) => LayeredMemoryItem.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
    final counts = <String, int>{};
    final rawCounts = json['layer_counts'];
    if (rawCounts is Map) {
      rawCounts.forEach((key, value) {
        if (value is num) {
          counts[key.toString()] = value.toInt();
        }
      });
    }
    return LayeredMemoryListResult(
      items: items,
      total: (json['total'] as num?)?.toInt() ?? items.length,
      layerCounts: Map<String, int>.unmodifiable(counts),
    );
  }

  final List<LayeredMemoryItem> items;
  final int total;
  final Map<String, int> layerCounts;
}

class LayeredMemoryLineage {
  const LayeredMemoryLineage({required this.current, required this.history});

  factory LayeredMemoryLineage.fromJson(Map<String, dynamic> json) {
    final currentMap = json['current'] is Map
        ? Map<String, dynamic>.from(json['current'] as Map)
        : const <String, dynamic>{};
    final history = (json['history'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .map(
          (item) => LayeredMemoryItem.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
    return LayeredMemoryLineage(
      current: LayeredMemoryItem.fromJson(currentMap),
      history: history,
    );
  }

  final LayeredMemoryItem current;
  final List<LayeredMemoryItem> history;
}

class LayeredMemoryDraft {
  const LayeredMemoryDraft({
    required this.layer,
    required this.category,
    required this.text,
    this.scope = 'global',
    this.evidence,
    this.subject,
    this.aliases = const <String>[],
    this.factKey,
    this.topic,
    this.procedureKey,
    this.procedureDomain,
    this.enabled = true,
    this.requiresConfirmation = false,
    this.attribution = 'user_explicit',
    this.confidence = 0.95,
    this.intentStatus = 'none',
    this.taskRef,
    this.sourceThreadId,
    this.sourceTurnId,
    this.eventAt,
    this.validFrom,
  });

  final String layer;
  final String category;
  final String text;
  final String scope;
  final String? evidence;
  final String? subject;
  final List<String> aliases;
  final String? factKey;
  final String? topic;
  final String? procedureKey;
  final String? procedureDomain;
  final bool enabled;
  final bool requiresConfirmation;
  final String attribution;
  final double confidence;
  final String intentStatus;
  final String? taskRef;
  final String? sourceThreadId;
  final String? sourceTurnId;
  final DateTime? eventAt;
  final DateTime? validFrom;

  Map<String, Object?> toJson() {
    final normalizedScope = scope.trim().isEmpty ? 'global' : scope.trim();
    final cleanedAliases = aliases
        .map((alias) => alias.trim())
        .where((alias) => alias.isNotEmpty)
        .toList(growable: false);
    final payload = <String, Object?>{
      'layer': layer,
      'category': category,
      'scope': normalizedScope,
      'text': text.trim(),
      'enabled': enabled,
      'requires_confirmation': requiresConfirmation,
      'attribution': attribution,
      'confidence': confidence,
      'intent_status': intentStatus,
    };
    void putIfNotEmpty(String key, String? value) {
      final trimmed = value?.trim();
      if (trimmed != null && trimmed.isNotEmpty) {
        payload[key] = trimmed;
      }
    }

    putIfNotEmpty('evidence', evidence);
    putIfNotEmpty('subject', subject);
    if (cleanedAliases.isNotEmpty) {
      payload['aliases'] = cleanedAliases;
    }
    putIfNotEmpty('fact_key', factKey);
    putIfNotEmpty('topic', topic);
    putIfNotEmpty('procedure_key', procedureKey);
    putIfNotEmpty('procedure_domain', procedureDomain);
    putIfNotEmpty('task_ref', taskRef);
    putIfNotEmpty('source_thread_id', sourceThreadId);
    putIfNotEmpty('source_turn_id', sourceTurnId);
    if (eventAt != null) {
      payload['event_at'] = eventAt!.toUtc().toIso8601String();
    }
    if (validFrom != null) {
      payload['valid_from'] = validFrom!.toUtc().toIso8601String();
    }
    return payload;
  }
}

class LayeredMemoryPatch {
  const LayeredMemoryPatch({
    this.text,
    this.scope,
    this.aliases,
    this.enabled,
    this.requiresConfirmation,
    this.intentStatus,
    this.expectedRevision,
  });

  final String? text;
  final String? scope;
  final List<String>? aliases;
  final bool? enabled;
  final bool? requiresConfirmation;
  final String? intentStatus;
  final int? expectedRevision;

  bool get isEmpty => toJson().isEmpty;

  Map<String, Object?> toJson() {
    final payload = <String, Object?>{};
    if (text != null) {
      payload['text'] = text!.trim();
    }
    if (scope != null) {
      payload['scope'] = scope!.trim();
    }
    if (aliases != null) {
      payload['aliases'] = aliases!
          .map((alias) => alias.trim())
          .where((alias) => alias.isNotEmpty)
          .toList(growable: false);
    }
    if (enabled != null) {
      payload['enabled'] = enabled;
    }
    if (requiresConfirmation != null) {
      payload['requires_confirmation'] = requiresConfirmation;
    }
    if (intentStatus != null) {
      payload['intent_status'] = intentStatus!.trim();
    }
    if (expectedRevision != null) {
      payload['expected_revision'] = expectedRevision;
    }
    return payload;
  }
}
