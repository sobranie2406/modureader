import 'dart:convert';
import 'dart:io';

import 'package:modu_reader/service/ai/reading_skill_registry.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/ai/reading_request_snapshot.dart';
import 'package:modu_reader/service/ai/reading_skill_execution.dart';
import 'package:modu_reader/utils/get_path/get_cache_dir.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:path/path.dart' as p;
import 'package:langchain_core/chat_models.dart';

String aiHistoryKey(String scope,
    {String? skillId, String? homePromptId, String? screen}) {
  if (skillId == aiDictionarySkillId ||
      skillId == aiDictionaryWebSkillId ||
      scope == 'knowledge') {
    return 'skill.$aiDictionarySkillId';
  }
  if (skillId != null && skillId != selectionToolbarSkillId) {
    return 'skill.$skillId';
  }
  if (homePromptId != null) return 'home.$homePromptId';
  if (screen != null &&
      screen != 'reader' &&
      screen != 'library' &&
      screen != 'lookup.book') {
    return 'screen.$screen';
  }
  return scope;
}

class AiChatHistoryEntry {
  static const Object _unchanged = Object();

  const AiChatHistoryEntry({
    required this.id,
    required this.scope,
    required this.serviceId,
    required this.model,
    required this.createdAt,
    required this.updatedAt,
    required this.messages,
    required this.completed,
    this.homePromptId,
    this.readingRequest,
    this.skillLabels = const {},
    this.historyKey,
    this.replyVersions = const {},
    this.selectedReplyVersion = const {},
    this.usageRecordIds = const {},
  });

  final String id;
  final String scope;
  final String serviceId;
  final String model;
  final int createdAt;
  final int updatedAt;
  final List<ChatMessage> messages;
  final bool completed;
  final String? homePromptId;
  final ReadingRequestSnapshot? readingRequest;

  /// Human-message index to skill name; display metadata, not model context.
  final Map<int, String> skillLabels;
  final String? historyKey;

  /// Assistant-message index to its selectable regenerated replies. Only
  /// replies that were regenerated at least once have more than one entry;
  /// the message at that index always holds the selected version.
  final Map<int, List<AiReplyVersion>> replyVersions;

  /// Assistant-message index to the selected index inside [replyVersions].
  final Map<int, int> selectedReplyVersion;

  /// Assistant-message index to the local AI usage record of that reply.
  final Map<int, String> usageRecordIds;

  String get effectiveHistoryKey {
    if (historyKey != null) return historyKey!;
    var skillId = readingRequest?.skillId;
    // Older follow-ups overwrote the request's skill; the first label remains.
    if (skillId == null) {
      final label = skillLabels[0];
      final first =
          messages.whereType<HumanChatMessage>().firstOrNull?.contentAsString;
      for (final skill in ReadingSkillRegistry.current.promptDefinitions) {
        if ((label != null &&
                ModuStrings.isDefault(
                    'skill_${skill.id}_name', label, skill.name)) ||
            (first != null && skill.isDefaultPrompt(first))) {
          skillId = skill.id;
          break;
        }
      }
    }
    return aiHistoryKey(scope, skillId: skillId, homePromptId: homePromptId);
  }

  AiChatHistoryEntry copyWith({
    List<ChatMessage>? messages,
    int? updatedAt,
    bool? completed,
    String? scope,
    String? serviceId,
    String? model,
    Object? homePromptId = _unchanged,
    Object? readingRequest = _unchanged,
    Map<int, String>? skillLabels,
    String? historyKey,
    Map<int, List<AiReplyVersion>>? replyVersions,
    Map<int, int>? selectedReplyVersion,
    Map<int, String>? usageRecordIds,
  }) {
    return AiChatHistoryEntry(
      id: id,
      scope: scope ?? this.scope,
      serviceId: serviceId ?? this.serviceId,
      model: model ?? this.model,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages,
      skillLabels: skillLabels ?? this.skillLabels,
      historyKey: historyKey ?? this.historyKey,
      replyVersions: replyVersions ?? this.replyVersions,
      selectedReplyVersion:
          selectedReplyVersion ?? this.selectedReplyVersion,
      usageRecordIds: usageRecordIds ?? this.usageRecordIds,
      completed: completed ?? this.completed,
      homePromptId: identical(homePromptId, _unchanged)
          ? this.homePromptId
          : homePromptId as String?,
      readingRequest: identical(readingRequest, _unchanged)
          ? this.readingRequest
          : readingRequest as ReadingRequestSnapshot?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'scope': scope,
      'historyKey': effectiveHistoryKey,
      'serviceId': serviceId,
      'model': model,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
      'completed': completed,
      'messages': messages.map((m) => m.toMap()).toList(growable: false),
      if (skillLabels.isNotEmpty)
        'skillLabels':
            skillLabels.map((index, label) => MapEntry('$index', label)),
      if (homePromptId != null) 'homePromptId': homePromptId,
      if (readingRequest != null) 'readingRequest': readingRequest!.toJson(),
      if (replyVersions.isNotEmpty)
        'replyVersions': {
          for (final entry in replyVersions.entries)
            '${entry.key}': entry.value
                .map((version) => version.toJson())
                .toList(growable: false),
        },
      if (selectedReplyVersion.isNotEmpty)
        'selectedReplyVersion': {
          for (final entry in selectedReplyVersion.entries)
            '${entry.key}': entry.value,
        },
      if (usageRecordIds.isNotEmpty)
        'usageRecordIds': {
          for (final entry in usageRecordIds.entries)
            '${entry.key}': entry.value,
        },
    };
  }

  factory AiChatHistoryEntry.fromJson(Map<String, dynamic> json) {
    final rawMessages = json['messages'];
    final messages = <ChatMessage>[];
    if (rawMessages is List) {
      for (final item in rawMessages) {
        if (item is Map<String, dynamic>) {
          messages.add(ChatMessage.fromMap(item));
        } else if (item is Map) {
          messages.add(ChatMessage.fromMap(
            item.map((key, value) => MapEntry(key.toString(), value)),
          ));
        }
      }
    }

    ReadingRequestSnapshot? readingRequest;
    try {
      if (json['readingRequest'] is Map) {
        readingRequest = ReadingRequestSnapshot.fromJson(
            Map<String, dynamic>.from(json['readingRequest']));
      }
    } catch (_) {
      // Keep readable conversation text, but disallow unsafe legacy replay.
    }
    final replyVersions = <int, List<AiReplyVersion>>{};
    if (json['replyVersions'] is Map) {
      for (final entry in (json['replyVersions'] as Map).entries) {
        final index = int.tryParse(entry.key.toString());
        if (index == null ||
            index < 0 ||
            index >= messages.length ||
            messages[index] is! AIChatMessage ||
            entry.value is! List) {
          continue;
        }
        final versions = <AiReplyVersion>[];
        for (final item in entry.value as List) {
          if (item is! Map) continue;
          try {
            versions.add(AiReplyVersion.fromJson(
                Map<String, dynamic>.from(item)));
          } catch (_) {
            // Skip only the damaged version; the other replies stay usable.
          }
        }
        if (versions.isNotEmpty) replyVersions[index] = versions;
      }
    }
    final selectedReplyVersion = <int, int>{};
    if (json['selectedReplyVersion'] is Map) {
      for (final entry in (json['selectedReplyVersion'] as Map).entries) {
        final index = int.tryParse(entry.key.toString());
        final versions = index == null ? null : replyVersions[index];
        if (index == null || versions == null) continue;
        final raw = entry.value;
        final selected =
            raw is num ? raw.toInt() : int.tryParse(raw.toString());
        if (selected != null && selected >= 0 && selected < versions.length) {
          selectedReplyVersion[index] = selected;
        }
      }
    }
    final usageRecordIds = <int, String>{};
    if (json['usageRecordIds'] is Map) {
      for (final entry in (json['usageRecordIds'] as Map).entries) {
        final index = int.tryParse(entry.key.toString());
        final value = entry.value;
        if (index == null ||
            index < 0 ||
            index >= messages.length ||
            messages[index] is! AIChatMessage) {
          continue;
        }
        if (value is String && value.isNotEmpty) {
          usageRecordIds[index] = value;
        }
      }
    }
    return AiChatHistoryEntry(
      id: json['id']?.toString() ?? '',
      scope: json['scope']?.toString() ?? _inferLegacyScope(messages),
      serviceId: json['serviceId']?.toString() ?? '',
      model: json['model']?.toString() ?? '',
      createdAt: json['createdAt'] is int
          ? json['createdAt'] as int
          : DateTime.now().millisecondsSinceEpoch,
      updatedAt: json['updatedAt'] is int
          ? json['updatedAt'] as int
          : DateTime.now().millisecondsSinceEpoch,
      completed: json['completed'] == true,
      messages: messages,
      skillLabels: {
        if (json['skillLabels'] is Map)
          for (final entry in (json['skillLabels'] as Map).entries)
            if (int.tryParse(entry.key.toString()) case final int index)
              if (index >= 0 &&
                  index < messages.length &&
                  messages[index] is HumanChatMessage &&
                  entry.value is String &&
                  (entry.value as String).isNotEmpty)
                index: entry.value as String,
      },
      homePromptId: json['homePromptId']?.toString(),
      historyKey:
          json['historyKey'] is String ? json['historyKey'] as String : null,
      readingRequest: readingRequest,
      replyVersions: replyVersions,
      selectedReplyVersion: selectedReplyVersion,
      usageRecordIds: usageRecordIds,
    );
  }
}

/// One saved assistant reply. Regenerating keeps earlier replies as
/// selectable versions instead of overwriting them.
class AiReplyVersion {
  const AiReplyVersion({
    required this.content,
    this.usageRecordId,
    this.model = '',
    this.serviceId = '',
    this.createdAt = 0,
    this.completed = true,
  });

  final String content;
  final String? usageRecordId;
  final String model;
  final String serviceId;
  final int createdAt;
  final bool completed;

  Map<String, dynamic> toJson() => {
        'content': content,
        if (usageRecordId != null) 'usageRecordId': usageRecordId,
        if (model.isNotEmpty) 'model': model,
        if (serviceId.isNotEmpty) 'serviceId': serviceId,
        if (createdAt > 0) 'createdAt': createdAt,
        'completed': completed,
      };

  factory AiReplyVersion.fromJson(Map<String, dynamic> json) =>
      AiReplyVersion(
        content: json['content']?.toString() ?? '',
        usageRecordId: json['usageRecordId']?.toString(),
        model: json['model']?.toString() ?? '',
        serviceId: json['serviceId']?.toString() ?? '',
        createdAt: json['createdAt'] is int
            ? json['createdAt'] as int
            : int.tryParse('${json['createdAt']}') ?? 0,
        completed: json['completed'] != false,
      );
}

String _inferLegacyScope(List<ChatMessage> messages) {
  String firstHumanPrompt = '';
  for (final message in messages) {
    if (message is HumanChatMessage) {
      firstHumanPrompt = message.contentAsString.trim();
      if (firstHumanPrompt.isNotEmpty) break;
    }
  }
  if (firstHumanPrompt.isEmpty) return 'library';

  final matchesCurrentSkill = ReadingSkillRegistry.current.promptDefinitions.any(
    (skill) => skill.isDefaultPrompt(firstHumanPrompt),
  );
  if (matchesCurrentSkill) return 'reader';

  // Prompts written by the reader panel before scoped history was added.
  const legacyReaderMarkers = <String>[
    '当前章节',
    '当前阅读内容',
    '当前内容涉及的人物',
    '当前内容中的生词',
    '当前内容中的论证',
    '当前选中的原文',
  ];
  if (legacyReaderMarkers.any(firstHumanPrompt.contains)) return 'reader';

  return 'library';
}

class AiHistoryStore {
  static const String historyFileName = 'ai_history.json';
  static Future<void> _pendingWrite = Future<void>.value();

  // Every read-modify-write operation shares this queue, including deletion.
  static Future<T> _mutate<T>(Future<T> Function(File) action) {
    final operation =
        _pendingWrite.then((_) async => action(await _resolveFile()));
    _pendingWrite =
        operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return operation;
  }

  static Future<List<AiChatHistoryEntry>> readHistory() => _mutate(_read);

  /// Read the latest committed history file without joining the write queue.
  /// Mutations replace the file atomically (temp file + rename), so a UI
  /// refresh sees either the previous or the next complete list and never
  /// blocks writers or waits behind them.
  static Future<List<AiChatHistoryEntry>> readLatestSnapshot() async =>
      _read(await _historyFile());

  static Future<List<AiChatHistoryEntry>> _read(File file,
      {bool backupCorrupt = false}) async {
    if (!await file.exists()) {
      return <AiChatHistoryEntry>[];
    }
    final history = <AiChatHistoryEntry>[];
    var damaged = false;
    // I/O failures propagate: an unreadable file must never be overwritten.
    final content = await file.readAsString();
    try {
      final decoded = json.decode(content);
      if (decoded is! List) {
        throw const FormatException('Expected history list');
      }
      for (final raw in decoded) {
        try {
          final entry = AiChatHistoryEntry.fromJson(
              Map<String, dynamic>.from(raw as Map));
          if (entry.id.isEmpty) {
            throw const FormatException('Missing history id');
          }
          history.add(entry);
        } catch (_) {
          damaged = true;
        }
      }
    } catch (_) {
      damaged = true;
    }
    if (damaged && backupCorrupt) {
      // Preserve exact bytes before repairing on the next explicit mutation.
      await file.copy(
          '${file.path}.corrupt-${DateTime.now().microsecondsSinceEpoch}');
    }
    return history;
  }

  static Future<void> _write(
      File file, List<AiChatHistoryEntry> entries) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
        json.encode(entries.map((e) => e.toJson()).toList()),
        flush: true);
    await temporary.rename(file.path);
  }

  static Future<void> upsertEntry(AiChatHistoryEntry entry) =>
      _mutate((file) async {
        final history = await _read(file, backupCorrupt: true);
        final existingIndex =
            history.indexWhere((element) => element.id == entry.id);

        if (existingIndex >= 0) {
          history[existingIndex] = entry;
        } else {
          history.add(entry);
        }

        history.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        await _write(file, history);
      });

  static Future<void> removeEntry(String id) => _mutate((file) async {
        final history = await _read(file, backupCorrupt: true);
        final filtered = history
            .where((element) => element.id != id)
            .toList(growable: false);
        await _write(file, filtered);
      });

  // Keep an empty destination so a legacy copy cannot resurrect cleared chats.
  static Future<void> clear() => _mutate((file) => _write(file, []));

  static Future<void> migrateLegacyHistory() => _mutate((_) async {});

  static Future<void> clearScope(String scope) => _mutate((file) async {
        if (!await file.exists()) return;

        final history = await _read(file, backupCorrupt: true);
        final remaining = history
            .where((entry) => entry.scope != scope)
            .toList(growable: false);
        await _write(file, remaining);
      });

  static Future<void> clearHistoryKey(String key) => _mutate((file) async {
        final history = await _read(file, backupCorrupt: true);
        await _write(
            file,
            history
                .where((entry) => entry.effectiveHistoryKey != key)
                .toList(growable: false));
      });

  static Future<File> _historyFile() async {
    final root =
        documentPath.isEmpty ? await getAnxDocumentsPath() : documentPath;
    return File(p.join(root, 'ai', historyFileName));
  }

  static Future<File> _resolveFile() async {
    final cacheDir = await getAnxCacheDir();
    final destination = await _historyFile();
    final directory = destination.parent;
    await directory.create(recursive: true);
    if (await cacheDir.exists()) {
      // Preserve the original bytes, including previously recovered corrupt files.
      await for (final entity in cacheDir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name != historyFileName &&
            !name.startsWith('$historyFileName.corrupt-')) {
          continue;
        }
        final target = File(p.join(directory.path, name));
        if (await target.exists()) continue;
        final temporary = File(
            '${target.path}.migrate-${DateTime.now().microsecondsSinceEpoch}');
        await temporary.writeAsBytes(await entity.readAsBytes(), flush: true);
        if (await target.exists()) {
          await temporary.delete();
        } else {
          await temporary.rename(target.path);
        }
      }
    }
    return destination;
  }
}
