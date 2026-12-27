import 'package:flutter_test/flutter_test.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:modu_reader/service/ai/ai_history.dart';

void main() {
  test('regenerated replies keep every version and the selected index', () {
    final entry = AiChatHistoryEntry(
      id: 'session',
      scope: 'reader',
      serviceId: 'deepseek',
      model: 'deepseek-flash',
      createdAt: 1,
      updatedAt: 5,
      messages: [
        ChatMessage.humanText('问题'),
        ChatMessage.ai('新回答'),
        ChatMessage.humanText('继续'),
        ChatMessage.ai('后续回答'),
      ],
      completed: true,
      replyVersions: const {
        1: [
          AiReplyVersion(
              content: '旧回答',
              usageRecordId: 'usage-1',
              model: 'm',
              serviceId: 's',
              createdAt: 2),
          AiReplyVersion(
              content: '新回答',
              usageRecordId: 'usage-2',
              model: 'm',
              serviceId: 's',
              createdAt: 4),
        ],
      },
      selectedReplyVersion: const {1: 1},
      usageRecordIds: const {1: 'usage-2', 3: 'usage-3'},
    );

    final restored = AiChatHistoryEntry.fromJson(entry.toJson());
    expect(restored.replyVersions[1], hasLength(2));
    expect(restored.replyVersions[1]![0].content, '旧回答');
    expect(restored.replyVersions[1]![0].usageRecordId, 'usage-1');
    expect(restored.replyVersions[1]![1].content, '新回答');
    expect(restored.replyVersions[1]![1].usageRecordId, 'usage-2');
    expect(restored.selectedReplyVersion[1], 1);
    expect(restored.usageRecordIds[1], 'usage-2');
    expect(restored.usageRecordIds[3], 'usage-3');
    expect(restored.messages[1].contentAsString, '新回答');

    final copied = restored.copyWith(selectedReplyVersion: {1: 0});
    expect(copied.replyVersions[1], hasLength(2));
    expect(copied.selectedReplyVersion[1], 0);
  });

  test('legacy history without versions restores empty maps', () {
    final restored = AiChatHistoryEntry.fromJson({
      'id': 'legacy',
      'scope': 'library',
      'serviceId': 's',
      'model': 'm',
      'createdAt': 1,
      'updatedAt': 2,
      'messages': [
        ChatMessage.humanText('hi').toMap(),
        ChatMessage.ai('hello').toMap(),
      ],
      'completed': true,
    });
    expect(restored.replyVersions, isEmpty);
    expect(restored.selectedReplyVersion, isEmpty);
    expect(restored.usageRecordIds, isEmpty);
    expect(restored.messages[1].contentAsString, 'hello');
  });

  test('out-of-range version metadata is ignored', () {
    final restored = AiChatHistoryEntry.fromJson({
      'id': 'session',
      'scope': 'library',
      'serviceId': 's',
      'model': 'm',
      'createdAt': 1,
      'updatedAt': 2,
      'messages': [
        ChatMessage.humanText('hi').toMap(),
        ChatMessage.ai('hello').toMap(),
      ],
      'completed': true,
      'replyVersions': {
        '0': [
          {'content': 'not an assistant message', 'usageRecordId': 'x'},
        ],
        '5': [
          {'content': 'out of range'},
        ],
      },
      'selectedReplyVersion': {'1': 9},
      'usageRecordIds': {'0': 'bad', '1': 'ok'},
    });
    expect(restored.replyVersions, isEmpty);
    expect(restored.selectedReplyVersion, isEmpty);
    expect(restored.usageRecordIds, {1: 'ok'});
  });
}
