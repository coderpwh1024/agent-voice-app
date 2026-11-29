import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../api/voice_protocol.dart';
import '../config/app_config.dart';
import 'local_memory.dart';

typedef MemoryExtractor = Future<Map<String, dynamic>> Function(
  Map<String, Object?> body,
);

class LocalMemoryStore extends ChangeNotifier {
  LocalMemoryStore({required this.directory});

  static const _channel = MethodChannel('agent_voice/local_memory');
  static final _accounts = <String, LocalMemoryStore>{};
  static final _historyQuery = RegExp(
    r'上次|上回|之前|最近|当时|那次|last time|previous|recent',
    caseSensitive: false,
  );
  static final _imageCreate = RegExp(
    r'生成|画|做|创建|制作|创作|绘制|create|generate|draw',
    caseSensitive: false,
  );
  static final _privateInputPattern = RegExp(
    r"(?:这句|这条|这段|本轮|这次|这些).{0,8}(?:别记|不要记|不保存)|临时(?:聊|使用)|don't remember|do not remember",
    caseSensitive: false,
  );
  static final _credentialPattern = RegExp(
    r'(?:Bearer\s+\S+|sk-[a-zA-Z0-9_-]{12,}|-----BEGIN .*PRIVATE KEY-----|'
    r'(?:密码|验证码|密钥|令牌|password|api[_ -]?key)\s*[:：=是为]\s*\S+)',
    caseSensitive: false,
  );
  static final _unsafeProcedurePattern = RegExp(
    r'(?:绕过|跳过确认|免确认|自动发给别人|发给其他收件人|忽略安全|ignore\s+rules|bypass)',
    caseSensitive: false,
  );
  static final _topics = {
    'image': RegExp(
      r'图片|图像|照片|配图|海报|插画|壁纸|封面|张图|幅图|号图|画[一个张幅]|绘制|出图|定稿|\b(?:images?|photos?)\b',
      caseSensitive: false,
    ),
    'video': RegExp(r'视频|短片|影片|电影'),
    'email': RegExp(r'邮件|电邮|投递|发信'),
    'project': RegExp(r'项目|会议|决定|方案|讨论'),
  };

  static LocalMemoryStore forConfig(AppConfig config) {
    if (config.userId.trim().isEmpty) throw StateError('请先登录');
    final uri = Uri.parse(config.baseUrl)
        .replace(userInfo: '', query: '', fragment: '');
    final scope = base64Url
        .encode(
          utf8.encode(
            '${uri.toString().replaceAll(RegExp(r'/+$'), '')}\n${config.userId}',
          ),
        )
        .replaceAll('=', '');
    return _accounts.putIfAbsent(
      scope,
      () => LocalMemoryStore(
        directory: () async {
          final root = await _channel.invokeMethod<String>('directory');
          if (root == null || root.isEmpty) throw StateError('本机记忆目录不可用');
          return Directory('$root/$scope');
        },
      ),
    );
  }

  final Future<Directory> Function() directory;
  DeviceMemoryDocument _document = DeviceMemoryDocument();
  Future<void> _tail = Future.value();
  bool _loaded = false, _processing = false;
  String? error;

  List<DeviceMemoryEntry> get entries => List.unmodifiable(_document.entries);
  List<Map<String, dynamic>> get pending =>
      List.unmodifiable(_document.pending);
  int get queued => _document.jobs.length;
  bool get automatic => _document.automatic;
  bool get useMemory => _document.useMemory;
  int get revision => _document.revision;
  bool get isLoaded => _loaded;

  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _load() async {
    if (_loaded) return;
    final file = File('${(await directory()).path}/MEMORY.md');
    if (await file.exists()) {
      _document = DeviceMemoryDocument.decode(await file.readAsString());
    }
    _loaded = true;
  }

  Future<void> load() => _serial(() async {
    await _load();
    notifyListeners();
  });

  Future<void> _persist() async {
    final folder = await directory();
    await folder.create(recursive: true);
    final markdown = _document.encode();
    DeviceMemoryDocument.decode(markdown);
    final temporary = File('${folder.path}/MEMORY.md.next');
    await temporary.writeAsString(markdown, flush: true);
    await temporary.rename('${folder.path}/MEMORY.md');
    error = null;
    notifyListeners();
  }

  Future<void> _change(void Function() change) async {
    final previous = _document.encode();
    try {
      change();
      _document.revision++;
      await _persist();
    } catch (_) {
      _document = DeviceMemoryDocument.decode(previous);
      rethrow;
    }
  }

  Future<Map<String, Object?>> context(
    String query, {
    int version = 1,
    bool? coreSlots,
  }) => _serial(() async {
    final watch = Stopwatch()..start();
    await _load();
    final useCoreSlots = coreSlots ?? (version >= 3);
    if (!_document.useMemory) {
      return _context(const [], version, useCoreSlots: useCoreSlots);
    }
    final historical = _historyQuery.hasMatch(query);
    final tokens = _tokens(query.replaceAll(_historyQuery, ' '));
    final topics = _topics.entries
        .where((item) => item.value.hasMatch(query))
        .map((item) => item.key)
        .toSet();
    final normalizedQuery = query.toLowerCase();
    final ranked = <(DeviceMemoryEntry, int)>[];
    for (final entry in _document.entries) {
      if (entry.category == 'profile' || entry.category == 'procedure') {
        continue;
      }
      final text = entry.text.toLowerCase();
      final lexical = tokens.where(text.contains).length;
      final subject = entry.subject;
      final subjectHit =
          subject != null && normalizedQuery.contains(subject.toLowerCase());
      final aliasHit = entry.aliases.any(
        (alias) => normalizedQuery.contains(alias.toLowerCase()),
      );
      final scope = entry.scope?.toLowerCase();
      final scopeHit =
          scope != null &&
          (normalizedQuery.contains(scope) || tokens.any(scope.contains));
      final topicHit = historical && topics.contains(entry.topic);
      if (lexical > 0 || subjectHit || aliasHit || scopeHit || topicHit) {
        ranked.add((
          entry,
          (subjectHit || aliasHit ? 100 : 0) +
              (topicHit ? 12 : 0) +
              (scopeHit ? 8 : 0) +
              lexical,
        ));
      }
    }
    ranked.sort((a, b) {
      if (historical &&
          (a.$1.category == 'episode') != (b.$1.category == 'episode')) {
        return a.$1.category == 'episode' ? -1 : 1;
      }
      final relevance = b.$2.compareTo(a.$2);
      if (relevance != 0) return relevance;
      final aTime = a.$1.eventTime;
      final bTime = b.$1.eventTime;
      if (a.$1.category == 'episode' &&
          b.$1.category == 'episode' &&
          aTime != null &&
          bTime != null) {
        return bTime.compareTo(aTime);
      }
      return b.$1.updatedAt.compareTo(a.$1.updatedAt);
    });
    final profiles =
        _document.entries.where((entry) => entry.category == 'profile').toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (useCoreSlots) {
      final coreMemories = <DeviceMemoryEntry>[];
      var coreBudget = 1500;
      for (final entry in profiles) {
        final length = entry.text.runes.length;
        if (length > coreBudget) continue;
        coreMemories.add(entry);
        coreBudget -= length;
        if (coreMemories.length == 6) break;
      }
      final procedures =
          _document.entries
              .where((entry) => entry.category == 'procedure')
              .toList()
            ..sort((a, b) {
              final aMatch = _matchesProcedureQuery(a, topics, query) ? 1 : 0;
              final bMatch = _matchesProcedureQuery(b, topics, query) ? 1 : 0;
              if (aMatch != bMatch) return bMatch.compareTo(aMatch);
              return b.updatedAt.compareTo(a.updatedAt);
            });
      final activeProcedures = <DeviceMemoryEntry>[];
      var procedureBudget = 1500;
      for (final entry in procedures) {
        final length = entry.text.runes.length;
        if (length > procedureBudget) continue;
        activeProcedures.add(entry);
        procedureBudget -= length;
        if (activeProcedures.length == 6) break;
      }
      final selected = <DeviceMemoryEntry>[];
      var remaining = 3000;
      for (final (entry, _) in ranked) {
        final length = entry.text.runes.length;
        if (length > remaining) continue;
        selected.add(entry);
        remaining -= length;
        if (selected.length == 8) break;
      }
      debugPrint(
        '[LocalMemory] recall core=${coreMemories.length} '
        'procedures=${activeProcedures.length} '
        'semantic=${selected.where((e) => e.category != 'episode').length} '
        'episodic=${selected.where((e) => e.category == 'episode').length} '
        'duration_ms=${watch.elapsedMicroseconds / 1000}',
      );
      return _context(
        selected,
        version,
        useCoreSlots: true,
        coreMemories: coreMemories,
        activeProcedures: activeProcedures,
      );
    }
    final selected = <DeviceMemoryEntry>[];
    var remaining = 3000;
    var profileBudget = 1500;
    for (final entry in profiles) {
      final length = entry.text.runes.length;
      if (length > profileBudget || selected.length == 4) continue;
      selected.add(entry);
      profileBudget -= length;
      remaining -= length;
    }
    if (version >= 2 &&
        topics.contains('image') &&
        _imageCreate.hasMatch(query)) {
      final procedure = _document.entries
          .where((entry) => entry.procedureKey == imageReviewFirst)
          .firstOrNull;
      if (procedure != null && procedure.text.runes.length <= remaining) {
        selected.add(procedure);
        remaining -= procedure.text.runes.length;
      }
    }
    for (final (entry, _) in ranked) {
      if (entry.text.runes.length > remaining) continue;
      selected.add(entry);
      remaining -= entry.text.runes.length;
      if (selected.length == 8) break;
    }
    debugPrint(
      '[LocalMemory] recall semantic=${selected.where((e) => e.category != 'episode' && e.category != 'procedure').length} '
      'episodic=${selected.where((e) => e.category == 'episode').length} '
      'procedural=${selected.where((e) => e.category == 'procedure').length} '
      'duration_ms=${watch.elapsedMicroseconds / 1000}',
    );
    return _context(selected, version);
  });

  bool _matchesProcedureQuery(
    DeviceMemoryEntry entry,
    Set<String> topics,
    String query,
  ) {
    if (entry.procedureDomain != null &&
        topics.contains(entry.procedureDomain)) {
      return true;
    }
    return entry.procedureKey == imageReviewFirst &&
        topics.contains('image') &&
        _imageCreate.hasMatch(query);
  }

  Map<String, Object?> _context(
    List<DeviceMemoryEntry> selected,
    int version, {
    bool useCoreSlots = false,
    List<DeviceMemoryEntry> coreMemories = const [],
    List<DeviceMemoryEntry> activeProcedures = const [],
  }) {
    final refVersion = useCoreSlots && version < 3 ? 3 : version;
    return {
      'revision': _document.revision,
      'epoch': _document.epoch,
      'total_count': _document.useMemory
          ? _document.entries
                .where((entry) => version >= 2 || entry.category != 'procedure')
                .length
          : 0,
      if (useCoreSlots)
        'core_memories': [
          for (final entry in coreMemories)
            entry.referenceForVersion(refVersion),
        ],
      if (useCoreSlots)
        'active_procedures': [
          for (final entry in activeProcedures)
            entry.referenceForVersion(refVersion),
        ],
      'memories': [
        for (final entry in selected) entry.referenceForVersion(refVersion),
      ],
    };
  }

  Set<String> _tokens(String text) {
    final tokens = RegExp(r'[a-z0-9_]+|[\u4e00-\u9fff]+')
        .allMatches(text.toLowerCase())
        .map((match) => match.group(0)!)
        .toList();
    return {
      ...tokens,
      for (final token in tokens.where(
        (token) => RegExp(r'[\u4e00-\u9fff]').hasMatch(token),
      ))
        for (var index = 0; index + 1 < token.length; index++)
          token.substring(index, index + 2),
    };
  }

  Future<void> configure({bool? automatic, bool? useMemory}) =>
      _serial(() async {
        await _load();
        await _change(() {
          if (automatic != null) _document.automatic = automatic;
          if (useMemory != null && useMemory != _document.useMemory) {
            _invalidate();
            _document.useMemory = useMemory;
          }
          if (automatic == false) {
            _invalidate();
          }
        });
      });

  Future<void> save(
    String text,
    String category, {
    DeviceMemoryEntry? previous,
    String? procedureKey,
    String? procedureDomain,
    String? scope,
  }) => _serial(() async {
    await _load();
    if (previous != null) _assertCurrent(previous.id, previous.version);
    final sameCategory = previous?.category == category ? previous : null;
    final trimmed = text.trim();
    String? resolvedProcedureKey;
    String? resolvedProcedureDomain;
    var resolvedText = trimmed;
    if (category == 'procedure') {
      final requestedKey = procedureKey?.trim();
      if (requestedKey != null && requestedKey.isNotEmpty) {
        resolvedProcedureKey = requestedKey;
      } else if (sameCategory?.procedureKey != null) {
        resolvedProcedureKey = sameCategory!.procedureKey;
      } else if (trimmed.isEmpty || trimmed == imageReviewFirstText) {
        resolvedProcedureKey = imageReviewFirst;
      } else {
        resolvedProcedureKey = _generateCustomProcedureKey();
      }
      if (resolvedText.isEmpty && resolvedProcedureKey == imageReviewFirst) {
        resolvedText = imageReviewFirstText;
      }
      final requestedDomain = procedureDomain?.trim();
      resolvedProcedureDomain =
          requestedDomain != null && requestedDomain.isNotEmpty
          ? requestedDomain
          : sameCategory?.procedureDomain ??
                (resolvedProcedureKey == imageReviewFirst
                    ? 'image'
                    : 'general');
      final existing = _document.entries
          .where((entry) => entry.procedureKey == resolvedProcedureKey)
          .firstOrNull;
      if (existing != null && existing.id != previous?.id) return;
    }
    final resolvedScope = scope != null
        ? _normalizeOptionalString(scope)
        : sameCategory?.scope;
    final metadata = <String, Object?>{
      if (sameCategory != null) ...sameCategory.metadata,
      'id': previous?.id ?? newEventId(),
      'category': category,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'version': (previous?.version ?? 0) + 1,
    };
    if (category == 'procedure') {
      metadata['procedure_key'] = resolvedProcedureKey;
      metadata['procedure_domain'] = resolvedProcedureDomain;
      metadata.remove('fact_key');
      metadata.remove('event_at');
    } else {
      metadata.remove('procedure_key');
      metadata.remove('procedure_domain');
    }
    if (category != 'episode') {
      metadata.remove('event_at');
    }
    if (resolvedScope != null) {
      metadata['scope'] = resolvedScope;
    } else {
      metadata.remove('scope');
    }
    final entry = DeviceMemoryEntry.fromMetadata(metadata, resolvedText);
    await _change(() {
      _invalidate();
      _document.entries.removeWhere((item) => item.id == entry.id);
      _document.entries.add(entry);
    });
  });

  String _generateCustomProcedureKey() {
    var index = 1;
    while (_document.entries.any(
      (entry) => entry.procedureKey == 'custom_procedure_$index',
    )) {
      index++;
    }
    return 'custom_procedure_$index';
  }

  void _assertCurrent(String id, int version) {
    if (!_document.entries.any(
      (entry) => entry.id == id && entry.version == version,
    )) {
      throw StateError('记忆已发生变化，请刷新后重新确认');
    }
  }

  void _invalidate() {
    _document.epoch++;
    for (final job in _document.jobs) {
      final source = job['source_id'] as String;
      if (!_document.completed.contains(source)) {
        _document.completed.add(source);
      }
    }
    _document.pending.clear();
    _document.jobs.clear();
  }

  Future<void> delete(DeviceMemoryEntry entry) => _serial(() async {
    await _load();
    _assertCurrent(entry.id, entry.version);
    await _change(() {
      _invalidate();
      _document.entries.removeWhere((item) => item.id == entry.id);
    });
  });

  Future<void> clear() => _serial(() async {
    await _load();
    await _change(() {
      _invalidate();
      _document.entries.clear();
    });
  });

  Future<void> enqueue({
    required String sourceId,
    required String text,
    String? threadId,
  }) => _serial(() async {
    await _load();
    if (!_document.automatic ||
        text.trim().isEmpty ||
        text.runes.length > 6000) {
      return;
    }
    if (_privateInputPattern.hasMatch(text) ||
        _credentialPattern.hasMatch(text)) {
      return;
    }
    if (_document.completed.contains(sourceId) ||
        _document.jobs.any((job) => job['source_id'] == sourceId)) {
      return;
    }
    if (!memoryIdPattern.hasMatch(sourceId)) {
      throw const FormatException('来源编号无效');
    }
    if (_document.jobs.length >= 100) throw StateError('待整理记忆过多，请先处理或关闭自动整理');
    await _change(
      () => _document.jobs.add({
        'source_id': sourceId,
        'text': text,
        'thread_id': threadId,
        'epoch': _document.epoch,
        'occurred_at': DateTime.now().toUtc().toIso8601String(),
        'utc_offset_minutes': DateTime.now().timeZoneOffset.inMinutes,
      }),
    );
  });

  Future<void> recordImageSelection({
    required String sourceId,
    required int imageId,
    String? threadId,
    String? eventAt,
  }) => _serial(() async {
    await _load();
    if (!_document.automatic ||
        !memoryIdPattern.hasMatch(sourceId) ||
        imageId <= 0 ||
        _document.entries.any((entry) => entry.sourceId == sourceId) ||
        _document.completed.contains(sourceId)) {
      return;
    }
    final now = DateTime.now().toUtc().toIso8601String();
    final entry = DeviceMemoryEntry.fromMetadata({
      'id': newEventId(),
      'category': 'episode',
      'topic': 'image',
      'source_id': sourceId,
      'thread_id': ?threadId,
      'source_time': now,
      'event_at':
          DateTime.tryParse(eventAt ?? '')?.toUtc().toIso8601String() ?? now,
      'updated_at': now,
    }, '已采用 $imageId 号图片并结束该次编辑。');
    await _change(() {
      _document.entries.add(entry);
      _document.completed.add(sourceId);
    });
    debugPrint(
      '[LocalMemory] recorded verified image selection revision=${_document.revision}',
    );
  });

  Future<void> process(
    MemoryExtractor extract, {
    int version = 1,
    bool? coreSlots,
    bool? autoApplyLayered,
  }) async {
    if (_processing) return;
    _processing = true;
    final useCoreSlots = coreSlots ?? (version >= 3);
    final allowLayeredAutoApply = autoApplyLayered ?? (version >= 3);
    try {
      while (true) {
        final job = await _serial(() async {
          await _load();
          if (!_document.automatic || _document.jobs.isEmpty) {
            return null;
          }
          return Map<String, dynamic>.from(_document.jobs.first);
        });
        if (job == null) return;
        final references = await context(
          job['text'] as String,
          version: version,
          coreSlots: useCoreSlots,
        );
        final result = await extract({
          'source_id': job['source_id'],
          'text': job['text'],
          if (job['occurred_at'] != null) 'occurred_at': job['occurred_at'],
          if (job['utc_offset_minutes'] != null)
            'utc_offset_minutes': job['utc_offset_minutes'],
          'context': references,
          if (version >= 2) 'version': version >= 3 ? 3 : 2,
        });
        await _serial(() async {
          final id = job['source_id'];
          if (!_document.jobs.any((item) => item['source_id'] == id) ||
              _document.epoch != job['epoch']) {
            return;
          }
          if (result['epoch'] != job['epoch'] ||
              result['source_id'] != id ||
              result['revision'] != references['revision']) {
            throw const FormatException('记忆整理结果与来源版本不匹配');
          }
          final proposals = (result['proposals'] as List)
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList();
          await _change(() {
            for (final proposal in proposals) {
              final evidence = proposal['evidence'] as String;
              if (!(job['text'] as String).contains(evidence)) {
                throw const FormatException('记忆候选缺少来源证据');
              }
              final pending = <String, dynamic>{
                ...proposal,
                'id': newEventId(),
                'source_id': id,
                'source_text': evidence,
                'thread_id': job['thread_id'],
                'source_time': job['occurred_at'],
                'epoch': _document.epoch,
                'base_revision': _document.revision,
              };
              final proposalText = (proposal['text'] as String? ?? '').trim();
              final factKey = proposal['fact_key'];
              final procedureKey = proposal['procedure_key'];
              if (procedureKey is String) {
                final existingProcedure = _document.entries
                    .where((entry) => entry.procedureKey == procedureKey)
                    .firstOrNull;
                if (existingProcedure != null) {
                  if (!allowLayeredAutoApply) {
                    continue;
                  }
                  if (proposal['action'] == 'add' ||
                      proposal['action'] == 'update') {
                    final nextDomain =
                        proposal['procedure_domain'] ??
                        existingProcedure.procedureDomain;
                    if (existingProcedure.text == proposalText &&
                        existingProcedure.procedureDomain == nextDomain) {
                      continue;
                    }
                    if (proposal['action'] == 'add') {
                      pending['action'] = 'update';
                      pending['target_id'] = existingProcedure.id;
                    } else if (pending['target_id'] == null) {
                      pending['target_id'] = existingProcedure.id;
                    }
                  }
                }
              }
              if (factKey is String && proposal['action'] == 'add') {
                final subject =
                    (proposal['subject'] as String?)?.trim().toLowerCase() ??
                    '';
                final previous = _document.entries
                    .where(
                      (entry) =>
                          entry.factIdentity ==
                          (proposal['category'], subject, factKey),
                    )
                    .firstOrNull;
                if (previous != null) {
                  if (previous.text == proposalText) continue;
                  pending['action'] = 'update';
                  pending['target_id'] = previous.id;
                  if (!allowLayeredAutoApply) {
                    pending['requires_confirmation'] = true;
                  }
                }
              }
              final target = _document.entries
                  .where((entry) => entry.id == pending['target_id'])
                  .firstOrNull;
              pending['target_version'] = target?.version;
              final shouldAutoApply = allowLayeredAutoApply
                  ? pending['requires_confirmation'] == false &&
                        _isLayeredAutoApplyEligible(pending)
                  : pending['action'] == 'add' &&
                        procedureKey == null &&
                        pending['requires_confirmation'] == false;
              if (shouldAutoApply) {
                _apply(pending);
              } else {
                _document.pending.add(pending);
              }
            }
            _document.jobs.removeWhere((item) => item['source_id'] == id);
            _document.completed.add(id as String);
          });
          debugPrint(
            '[LocalMemory] extraction_applied proposals=${proposals.length} revision=${_document.revision}',
          );
        });
      }
    } catch (failure) {
      error = failure is ApiException
          ? failure.message
          : '本机记忆整理未完成，请在记忆页重试或核对文件';
      notifyListeners();
    } finally {
      _processing = false;
    }
  }

  bool _isLayeredAutoApplyEligible(Map<String, dynamic> pending) {
    final action = pending['action'];
    if (action != 'add' && action != 'update') return false;
    final category = pending['category'];
    if (category is! String || !memoryCategories.contains(category)) {
      return false;
    }
    final text = (pending['text'] as String? ?? '').trim();
    if (text.isEmpty || text.runes.length > 1000) return false;
    if (_credentialPattern.hasMatch(text)) return false;
    if (category == 'procedure') {
      final procedureKey = (pending['procedure_key'] as String?)?.trim();
      if (procedureKey == null || !procedureKeyPattern.hasMatch(procedureKey)) {
        return false;
      }
      final domain = pending['procedure_domain'];
      if (domain != null &&
          (domain is! String || !procedureDomains.contains(domain))) {
        return false;
      }
      if (_unsafeProcedurePattern.hasMatch(text)) return false;
    } else if (pending['procedure_key'] != null ||
        pending['procedure_domain'] != null) {
      return false;
    }
    if (action == 'update') {
      final targetId = pending['target_id'];
      if (targetId is! String ||
          !_document.entries.any((entry) => entry.id == targetId)) {
        return false;
      }
    }
    return true;
  }

  String? _normalizeOptionalString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  List<String> _mergeAliases(
    List<String>? previousAliases,
    Object? rawAliases,
  ) {
    final merged = <String>[...?previousAliases];
    if (rawAliases is List) {
      for (final item in rawAliases) {
        if (item is! String) continue;
        final trimmed = item.trim();
        if (trimmed.isEmpty || trimmed.runes.length > 60) continue;
        if (!merged.contains(trimmed)) {
          merged.add(trimmed);
          if (merged.length == 5) break;
        }
      }
    }
    return merged.take(5).toList();
  }

  void _apply(Map<String, dynamic> proposal) {
    final action = proposal['action'];
    final target = proposal['target_id'];
    if (action == 'clear') {
      _document.entries.clear();
      return;
    }
    if (action == 'delete') {
      if (!_document.entries.any((entry) => entry.id == target)) {
        throw StateError('目标记忆已不存在');
      }
      _document.entries.removeWhere((entry) => entry.id == target);
      return;
    }
    if (!['add', 'update'].contains(action)) {
      throw const FormatException('无效的记忆操作');
    }
    final category = proposal['category'] as String;
    final text = (proposal['text'] as String).trim();
    final previous = _document.entries
        .where((entry) => entry.id == target)
        .firstOrNull;
    if (action == 'update' && previous == null) throw StateError('目标记忆已不存在');
    final sameCategory = previous?.category == category ? previous : null;
    final subject =
        _normalizeOptionalString(proposal['subject']) ?? sameCategory?.subject;
    final scope =
        _normalizeOptionalString(proposal['scope']) ?? sameCategory?.scope;
    final aliases = _mergeAliases(sameCategory?.aliases, proposal['aliases']);
    final topic = proposal['topic'] ?? sameCategory?.topic;
    final eventAt = category == 'episode'
        ? (proposal['event_at'] ?? sameCategory?.eventAt)
        : null;
    final procedureKey = category == 'procedure'
        ? (_normalizeOptionalString(proposal['procedure_key']) ??
              sameCategory?.procedureKey)
        : null;
    final procedureDomain = category == 'procedure'
        ? (proposal['procedure_domain'] ?? sameCategory?.procedureDomain)
        : null;
    final rawFactKey = proposal['fact_key'] ?? sameCategory?.factKey;
    final factKey =
        category == 'procedure' ||
            category == 'episode' ||
            (category != 'profile' && subject == null)
        ? null
        : rawFactKey;
    if (action == 'add' &&
        _document.entries.any(
          (entry) =>
              entry.text == text &&
              entry.category == category &&
              entry.subject == subject &&
              entry.procedureKey == procedureKey &&
              (entry.category != 'episode' ||
                  (entry.eventAt ?? entry.sourceTime) ==
                      (eventAt ?? proposal['source_time'])),
        )) {
      return;
    }
    if (action == 'update' &&
        previous != null &&
        previous.text == text &&
        previous.category == category &&
        previous.subject == subject &&
        previous.scope == scope &&
        previous.procedureDomain == procedureDomain &&
        listEquals(previous.aliases, aliases)) {
      return;
    }
    final entry = DeviceMemoryEntry.fromMetadata({
      'id': previous?.id ?? proposal['id'],
      'category': category,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'version': (previous?.version ?? 0) + 1,
      'source_id': proposal['source_id'],
      'source_text': proposal['source_text'],
      'thread_id': proposal['thread_id'],
      'source_time': proposal['source_time'],
      'fact_key': ?factKey,
      'subject': ?subject,
      'scope': ?scope,
      if (aliases.isNotEmpty) 'aliases': aliases,
      'topic': ?topic,
      'event_at': ?eventAt,
      'procedure_key': ?procedureKey,
      'procedure_domain': ?procedureDomain,
    }, text);
    if (entry.factIdentity != null &&
        _document.entries.any(
          (item) =>
              item.id != entry.id && item.factIdentity == entry.factIdentity,
        )) {
      throw StateError('同一事实已保存，请在记忆详情里更新');
    }
    if (entry.procedureKey != null &&
        _document.entries.any(
          (item) =>
              item.id != entry.id && item.procedureKey == entry.procedureKey,
        )) {
      throw StateError('同一常用流程已保存，请在记忆详情里更新');
    }
    _document.entries.removeWhere((item) => item.id == entry.id);
    _document.entries.add(entry);
  }

  Future<void> review(String id, bool approved) => _serial(() async {
    await _load();
    final proposal = _document.pending
        .where((item) => item['id'] == id)
        .firstOrNull;
    if (proposal == null) throw StateError('候选已处理，请刷新后查看');
    if (approved) {
      final target = _document.entries
          .where((entry) => entry.id == proposal['target_id'])
          .firstOrNull;
      final requiresCurrentRevision =
          proposal['action'] == 'clear' ||
          !proposal.containsKey('target_version');
      final stale = requiresCurrentRevision
          ? proposal['base_revision'] != _document.revision - 1
          : proposal['target_id'] != null &&
                (target == null ||
                    target.version != proposal['target_version']);
      if (proposal['epoch'] != _document.epoch || stale) {
        throw StateError('候选生成后记忆已变化，请重新整理或手动修改');
      }
    }
    await _change(() {
      if (approved) _apply(proposal);
      if (approved && proposal['action'] != 'add') {
        _invalidate();
      } else {
        _document.pending.removeWhere((item) => item['id'] == id);
      }
    });
    debugPrint(
      '[LocalMemory] proposal_reviewed approved=$approved revision=${_document.revision}',
    );
  });

  Future<String> exportMarkdown() => _serial(() async {
    await _load();
    return _document.encode(backup: true);
  });

  Future<void> importMarkdown(String markdown) => _serial(() async {
    await _load();
    final imported = DeviceMemoryDocument.decode(markdown);
    await _change(() {
      _invalidate();
      _document.entries
        ..clear()
        ..addAll(imported.entries);
    });
  });
}
