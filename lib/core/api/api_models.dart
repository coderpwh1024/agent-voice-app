import 'execution_models.dart';
import 'video_reference.dart';

class EmailCodeAccepted {
  const EmailCodeAccepted({required this.expiresInSeconds});

  factory EmailCodeAccepted.fromJson(Map<String, dynamic> json) =>
      EmailCodeAccepted(
        expiresInSeconds: json['expires_in_seconds'] as int? ?? 180,
      );

  final int expiresInSeconds;
}

class AuthUser {
  const AuthUser({
    required this.id,
    required this.nickname,
    required this.email,
    this.imageUrl,
  });

  factory AuthUser.fromJson(Map<String, dynamic> json) => AuthUser(
    id: (json['id'] as num).toInt(),
    nickname: json['nickname'] as String? ?? '',
    email: json['email'] as String? ?? '',
    imageUrl: json['image_url'] as String?,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'nickname': nickname,
    'email': email,
    'image_url': imageUrl,
  };

  final int id;
  final String nickname;
  final String email;
  final String? imageUrl;
}

class EmailAuthResult {
  const EmailAuthResult({
    required this.accessToken,
    required this.tokenType,
    required this.expiresAt,
    required this.isNewUser,
    required this.user,
  });

  factory EmailAuthResult.fromJson(Map<String, dynamic> json) =>
      EmailAuthResult(
        accessToken: json['access_token'] as String,
        tokenType: json['token_type'] as String? ?? 'bearer',
        expiresAt: json['expires_at'] as int,
        isNewUser: json['is_new_user'] as bool? ?? false,
        user: AuthUser.fromJson(json['user'] as Map<String, dynamic>),
      );

  final String accessToken;
  final String tokenType;
  final int expiresAt;
  final bool isNewUser;
  final AuthUser user;
}

class AgentCapability {
  const AgentCapability({
    required this.id,
    required this.description,
    required this.speechMode,
    required this.cancelExecution,
  });

  factory AgentCapability.fromJson(Map<String, dynamic> json) =>
      AgentCapability(
        id: json['id'] as String,
        description: json['description'] as String? ?? '',
        speechMode: json['speech_mode'] as String? ?? 'final_message',
        cancelExecution: json['cancel_execution'] as bool? ?? false,
      );

  final String id;
  final String description;
  final String speechMode;
  final bool cancelExecution;
}

class VoiceOption {
  const VoiceOption({
    required this.id,
    required this.name,
    this.description = '',
    this.languages = const ['zh', 'en'],
  });

  factory VoiceOption.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString().trim() ?? '';
    final name = json['name']?.toString().trim() ?? '';
    return VoiceOption(
      id: id,
      name: name.isEmpty ? id : name,
      description: json['description']?.toString().trim() ?? '',
      languages: (json['languages'] as List<dynamic>? ?? const ['zh', 'en'])
          .map((item) => item.toString())
          .toList(growable: false),
    );
  }

  factory VoiceOption.legacy(String id) => VoiceOption(id: id, name: id);

  final String id;
  final String name;
  final String description;
  final List<String> languages;

  String get displayName => name == id ? id : '$name · $id';
}

class VoiceCapabilities {
  const VoiceCapabilities({
    required this.enabled,
    required this.protocolVersion,
    required this.voiceOptions,
    required this.defaultVoice,
    required this.agents,
    required this.wakeWord,
    required this.clientVad,
    required this.audioMetricsSeconds,
    this.defaultAgent,
    this.sttModel,
    this.ttsModel,
    this.voiceCatalogModel,
    this.inputFormat = 'pcm16_16000_mono',
    this.outputFormat = 'pcm16_24000_mono',
    this.inputModes = const ['conversation'],
    this.localMemory = false,
    this.localMemoryVersion = 1,
    this.localMemoryCoreSlots = false,
    this.localMemoryAutoApplyLayered = false,
  });

  factory VoiceCapabilities.fromJson(Map<String, dynamic> json) {
    final legacyVoiceIds = (json['voices'] as List<dynamic>? ?? const [])
        .map((item) => item.toString().trim())
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
    final metadataById = <String, VoiceOption>{};
    for (final item in json['voice_options'] as List<dynamic>? ?? const []) {
      if (item is! Map) {
        continue;
      }
      final option = VoiceOption.fromJson(Map<String, dynamic>.from(item));
      if (option.id.isNotEmpty) {
        metadataById.putIfAbsent(option.id, () => option);
      }
    }
    final voiceIds = legacyVoiceIds.isNotEmpty
        ? legacyVoiceIds
        : metadataById.keys.toList(growable: false);
    final seenVoiceIds = <String>{};
    final voiceOptions = voiceIds
        .where(seenVoiceIds.add)
        .map((id) => metadataById[id] ?? VoiceOption.legacy(id))
        .where((option) => option.languages.contains('zh'))
        .toList(growable: false);
    final configuredDefault = json['default_voice']?.toString().trim();
    final defaultVoice =
        voiceOptions.any((option) => option.id == configuredDefault)
        ? configuredDefault
        : voiceOptions.firstOrNull?.id;
    final localMemoryMap = json['local_memory'] is Map
        ? Map<String, dynamic>.from(json['local_memory'] as Map)
        : null;
    final rawLayeredVersion = localMemoryMap?['layered_version'];
    final localMemoryVersion = rawLayeredVersion is int
        ? rawLayeredVersion.clamp(1, 3)
        : 1;
    final localMemoryCoreSlots = localMemoryMap == null
        ? false
        : localMemoryMap.containsKey('core_slots')
        ? localMemoryMap['core_slots'] == true
        : localMemoryVersion >= 3;
    final localMemoryAutoApplyLayered = localMemoryMap == null
        ? false
        : localMemoryMap.containsKey('auto_apply_layered')
        ? localMemoryMap['auto_apply_layered'] == true
        : localMemoryVersion >= 3;

    return VoiceCapabilities(
      enabled: json['enabled'] as bool? ?? false,
      protocolVersion: json['protocol_version'] as int? ?? 0,
      voiceOptions: voiceOptions,
      defaultVoice: defaultVoice,
      agents: (json['agents'] as List<dynamic>? ?? const [])
          .map((item) => AgentCapability.fromJson(item as Map<String, dynamic>))
          .toList(growable: false),
      wakeWord: WakeWordCapability.fromJson(
        Map<String, dynamic>.from(json['wake_word'] as Map? ?? const {}),
      ),
      clientVad: ClientVadCapability.fromJson(
        Map<String, dynamic>.from(json['client_vad'] as Map? ?? const {}),
      ),
      audioMetricsSeconds: json['audio_metrics_seconds'] as int? ?? 5,
      defaultAgent: json['default_agent'] as String?,
      sttModel: json['stt_model'] as String?,
      ttsModel: json['tts_model'] as String?,
      voiceCatalogModel: json['voice_catalog_model'] as String?,
      inputFormat: json['input_format'] as String? ?? 'pcm16_16000_mono',
      outputFormat: json['output_format'] as String? ?? 'pcm16_24000_mono',
      inputModes:
          (json['input_modes'] as List<dynamic>? ?? const ['conversation'])
              .whereType<String>()
              .toList(growable: false),
      localMemory:
          localMemoryMap != null &&
          localMemoryMap['enabled'] == true &&
          localMemoryMap['version'] == 1,
      localMemoryVersion: localMemoryVersion,
      localMemoryCoreSlots: localMemoryCoreSlots,
      localMemoryAutoApplyLayered: localMemoryAutoApplyLayered,
    );
  }

  final bool enabled;
  final bool localMemory;
  final int localMemoryVersion;
  final bool localMemoryCoreSlots;
  final bool localMemoryAutoApplyLayered;
  final int protocolVersion;
  final List<VoiceOption> voiceOptions;
  final String? defaultVoice;
  final List<AgentCapability> agents;
  final WakeWordCapability wakeWord;
  final ClientVadCapability clientVad;
  final int audioMetricsSeconds;
  final String? defaultAgent;
  final String? sttModel;
  final String? ttsModel;
  final String? voiceCatalogModel;
  final String inputFormat;
  final String outputFormat;
  final List<String> inputModes;

  String? selectVoice(String? selectedId) =>
      voices.contains(selectedId) ? selectedId : defaultVoice;

  bool get hasCompatibleAudioFormats =>
      inputFormat == 'pcm16_16000_mono' && outputFormat == 'pcm16_24000_mono';

  bool get hasMatchingVoiceCatalog =>
      voiceCatalogModel == null ||
      ttsModel == null ||
      voiceCatalogModel == ttsModel;

  String? get defaultAgentId {
    if (agents.any((agent) => agent.id == defaultAgent)) return defaultAgent;
    if (agents.any((agent) => agent.id == 'chatbot')) return 'chatbot';
    return agents.firstOrNull?.id;
  }

  AgentCapability? selectAgent(
    String? selectedId, {
    bool hasExistingThread = false,
  }) {
    final selected = agents
        .where((agent) => agent.id == selectedId)
        .firstOrNull;
    if (selected != null || hasExistingThread) return selected;
    return agents.where((agent) => agent.id == defaultAgentId).firstOrNull;
  }

  List<String> get voices =>
      voiceOptions.map((option) => option.id).toList(growable: false);

  VoiceOption? voiceOption(String? id) =>
      voiceOptions.where((option) => option.id == id).firstOrNull;
}

class WakeWordCapability {
  const WakeWordCapability({
    required this.enabled,
    required this.keyword,
    required this.confirmWithAsr,
    required this.preRollMs,
    required this.score,
    required this.threshold,
  });

  factory WakeWordCapability.fromJson(Map<String, dynamic> json) =>
      WakeWordCapability(
        enabled: json['enabled'] as bool? ?? false,
        keyword: json['keyword']?.toString() ?? '小美小美',
        confirmWithAsr: json['confirm_with_asr'] as bool? ?? true,
        preRollMs: json['pre_roll_ms'] as int? ?? 4000,
        score: (json['kws_score'] as num?)?.toDouble() ?? 1.5,
        threshold: (json['kws_threshold'] as num?)?.toDouble() ?? 0.25,
      );

  final bool enabled;
  final String keyword;
  final bool confirmWithAsr;
  final int preRollMs;
  final double score;
  final double threshold;
}

class ClientVadCapability {
  const ClientVadCapability({
    required this.enabled,
    required this.rmsDbfs,
    required this.speechFrames,
  });

  factory ClientVadCapability.fromJson(Map<String, dynamic> json) =>
      ClientVadCapability(
        enabled: json['enabled'] as bool? ?? true,
        rmsDbfs: (json['rms_dbfs'] as num?)?.toDouble() ?? -42,
        speechFrames: json['speech_frames'] as int? ?? 3,
      );

  final bool enabled;
  final double rmsDbfs;
  final int speechFrames;
}

class VoiceSession {
  const VoiceSession({
    required this.sessionId,
    required this.threadId,
    required this.agentId,
    required this.voice,
    required this.expiresAt,
    this.activation = 'tap',
    this.wakeStatus = 'not_required',
    this.inputMode = 'conversation',
  });

  factory VoiceSession.fromJson(Map<String, dynamic> json) => VoiceSession(
    sessionId: json['session_id'] as String,
    threadId: json['thread_id'] as String,
    agentId: json['agent_id'] as String,
    voice: json['voice'] as String,
    expiresAt: DateTime.parse(json['expires_at'] as String),
    activation: json['activation'] as String? ?? 'tap',
    wakeStatus: json['wake_status'] as String? ?? 'not_required',
    inputMode: json['input_mode'] as String? ?? 'conversation',
  );

  final String sessionId;
  final String threadId;
  final String agentId;
  final String voice;
  final DateTime expiresAt;
  final String activation;
  final String wakeStatus;
  final String inputMode;
}

enum MemoryStatus {
  disabled,
  saved,
  savedSearchFailed,
  writeFailed;

  static MemoryStatus? fromJson(Object? value) => switch (value) {
    'disabled' => disabled,
    'saved' => saved,
    'saved_search_failed' => savedSearchFailed,
    'write_failed' => writeFailed,
    _ => null,
  };

  String get label => switch (this) {
    disabled => '长期记忆未启用',
    saved => '记忆处理完成',
    savedSearchFailed => '记忆处理完成，本轮回忆暂不可用',
    writeFailed => '本轮记忆未保存',
  };

  bool get hasWarning => this == savedSearchFailed || this == writeFailed;
}

class ChatItem {
  const ChatItem({
    required this.role,
    required this.content,
    this.runId,
    this.execution,
    this.toolNames = const [],
    this.memoryStatus,
    this.video,
    this.videoResults,
  });

  factory ChatItem.fromJson(Map<String, dynamic> json) => ChatItem(
    role: json['type'] as String? ?? 'custom',
    content: json['content'] as String? ?? '',
    runId: json['run_id'] as String?,
    execution: ExecutionSnapshot.tryParse(
      json['response_metadata'] is Map
          ? (json['response_metadata'] as Map)['execution']
          : null,
    ),
    toolNames: (json['tool_calls'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => item['name']?.toString() ?? '')
        .where((name) => name.isNotEmpty)
        .toList(growable: false),
    video: VideoReference.tryParse(
      json['response_metadata'] is Map
          ? (json['response_metadata'] as Map)['video']
          : null,
    ),
    videoResults: VideoResultPage.tryParse(
      json['response_metadata'] is Map
          ? (json['response_metadata'] as Map)['video']
          : null,
    ),
    memoryStatus: MemoryStatus.fromJson(
      json['response_metadata'] is Map
          ? (json['response_metadata'] as Map)['memory_status']
          : null,
    ),
  );

  final String role;
  final String content;
  final String? runId;
  final ExecutionSnapshot? execution;
  final List<String> toolNames;
  final MemoryStatus? memoryStatus;
  final VideoReference? video;
  final VideoResultPage? videoResults;
}

class ThreadSummary {
  const ThreadSummary({
    required this.threadId,
    required this.agentId,
    required this.title,
    required this.updatedAt,
  });

  factory ThreadSummary.fromJson(Map<String, dynamic> json) => ThreadSummary(
    threadId: json['thread_id'] as String,
    agentId: json['agent_id'] as String,
    title: json['title'] as String?,
    updatedAt: json['updated_at'] == null
        ? null
        : DateTime.tryParse(json['updated_at'] as String),
  );

  final String threadId;
  final String agentId;
  final String? title;
  final DateTime? updatedAt;
}
