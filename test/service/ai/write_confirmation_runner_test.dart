import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:langchain/langchain.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/service/ai/write_confirmation.dart';

class _ScriptedModel extends FakeChatModel {
  _ScriptedModel(this.script) : super(responses: const ['unused']);

  final List<AIChatMessage> script;
  final List<List<ChatMessage>> requests = [];
  int _index = 0;

  @override
  Stream<ChatResult> stream(
    PromptValue input, {
    FakeChatModelOptions? options,
  }) {
    requests.add(input.toChatMessages());
    final message = script[_index < script.length ? _index : script.length - 1];
    _index++;
    return Stream<ChatResult>.value(ChatResult(
      id: 'scripted-$_index',
      output: message,
      finishReason: FinishReason.stop,
      metadata: const {},
      usage: const LanguageModelUsage(),
    ));
  }
}

AIChatMessage _toolCall(String id, String name, Map<String, dynamic> args) {
  return AIChatMessage(
    content: '',
    toolCalls: [
      AIChatMessageToolCall(
        id: id,
        name: name,
        arguments: args,
        argumentsRaw: jsonEncode(args),
      ),
    ],
  );
}

String _planObservation() => jsonEncode({
      'status': 'ok',
      'name': 'apply_book_tags',
      'data': {
        'requiresConfirmation': true,
        'plan': {
          'books': [
            {
              'bookId': 1,
              'bookTitle': 'Dune',
              'finalTags': [
                {'name': 'sci-fi', 'rgb': '0x33aa77'},
              ],
            },
          ],
          'createTags': [],
          'updateTags': [],
          'mergeTags': [],
          'bookChanges': [],
        },
        'conflicts': [],
      },
    });

Tool _writeTool() => Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'apply_book_tags',
      description: 'Plan tag changes.',
      inputJsonSchema: const {
        'type': 'object',
        'properties': <String, dynamic>{},
      },
      func: (_) async => _planObservation(),
      getInputFromJson: (json) => json,
    );

List<AIChatMessage> _script() => [
      _toolCall('call-1', 'apply_book_tags', {'books': []}),
      AIChatMessage(content: 'done'),
    ];

Future<_ScriptedModel> _runWithOutcome(
  WriteConfirmationOutcome outcome, {
  WriteConfirmationProposal? Function(WriteConfirmationProposal)? inspect,
}) async {
  final model = _ScriptedModel(_script());
  await CancelableLangchainRunner()
      .streamAgent(
        model: model,
        tools: [_writeTool()],
        history: const [],
        input: 'tag books',
        systemMessage: ChatMessage.system('test'),
        confirmWrite: (proposal, {cancelled}) async {
          inspect?.call(proposal);
          return outcome;
        },
      )
      .toList();
  return model;
}

String _messagesText(_ScriptedModel model) => model.requests
    .expand((messages) => messages)
    .map((message) => message.contentAsString)
    .join('\n');

void main() {
  test('parses a requiresConfirmation plan from tool output', () {
    final proposal = WriteConfirmationProposal.tryParse(_planObservation());
    expect(proposal, isNotNull);
    expect(proposal!.toolName, 'apply_book_tags');
    expect((proposal.plan['books'] as List), hasLength(1));
    expect(
      WriteConfirmationProposal.tryParse(
          '{"status":"ok","name":"x","data":{}}'),
      isNull,
    );
  });

  test('a rejected write returns the decision to the model', () async {
    WriteConfirmationProposal? seen;
    final model = await _runWithOutcome(
      const WriteConfirmationOutcome(
        decision: WriteConfirmationDecision.rejected,
        applied: false,
        message: 'The user rejected this write operation; nothing was applied.',
      ),
      inspect: (proposal) => seen = proposal,
    );
    expect(seen, isNotNull);
    expect(model.requests, hasLength(2));
    final text = _messagesText(model);
    expect(text, contains('"decision":"rejected"'));
    expect(text, contains('"applied":false'));
    expect(text, contains('nothing was applied'));
  });

  test('an allowed and applied write is reported as applied', () async {
    final model = await _runWithOutcome(
      const WriteConfirmationOutcome(
        decision: WriteConfirmationDecision.allowed,
        applied: true,
        message: 'The write was applied.',
      ),
    );
    final text = _messagesText(model);
    expect(text, contains('"decision":"allowed"'));
    expect(text, contains('"applied":true'));
  });

  test('a timeout is reported as not applied', () async {
    final model = await _runWithOutcome(
      const WriteConfirmationOutcome(
        decision: WriteConfirmationDecision.timeout,
        applied: false,
        message:
            'Confirmation timed out after 60 seconds; nothing was applied.',
      ),
    );
    final text = _messagesText(model);
    expect(text, contains('"decision":"timeout"'));
    expect(text, contains('"applied":false'));
  });

  test('a dismissed window is reported as ignored', () async {
    final model = await _runWithOutcome(
      const WriteConfirmationOutcome(
        decision: WriteConfirmationDecision.ignored,
        applied: false,
        message: 'The user dismissed the confirmation; nothing was applied.',
      ),
    );
    final text = _messagesText(model);
    expect(text, contains('"decision":"ignored"'));
    expect(text, contains('"applied":false'));
  });

  test('cancelling while waiting ends the run as ignored', () async {
    final started = Completer<void>();
    final model = _ScriptedModel(_script());
    final runner = CancelableLangchainRunner();
    final stream = runner.streamAgent(
      model: model,
      tools: [_writeTool()],
      history: const [],
      input: 'tag books',
      systemMessage: ChatMessage.system('test'),
      confirmWrite: (proposal, {cancelled}) {
        if (!started.isCompleted) started.complete();
        return Completer<WriteConfirmationOutcome>().future;
      },
    );
    final done = stream.drain<void>();
    await started.future;
    await runner.cancel();
    await done.timeout(const Duration(seconds: 2));
    expect(model.requests, hasLength(1));
  });

  test('cancelling the stream dismisses a pending confirmation', () async {
    final started = Completer<void>();
    final dismissed = Completer<void>();
    final runner = CancelableLangchainRunner();
    final subscription = runner
        .streamAgent(
          model: _ScriptedModel(_script()),
          tools: [_writeTool()],
          history: const [],
          input: 'tag books',
          systemMessage: ChatMessage.system('test'),
          confirmWrite: (proposal, {cancelled}) async {
            started.complete();
            await cancelled!;
            dismissed.complete();
            return const WriteConfirmationOutcome(
                decision: WriteConfirmationDecision.ignored, applied: false);
          },
        )
        .listen((_) {});
    await started.future;
    await subscription.cancel();
    await dismissed.future.timeout(const Duration(seconds: 2));
  });

  test('a non-write tool result is passed through unchanged', () async {
    final model = _ScriptedModel([
      _toolCall('call-1', 'calculator', {'expression': '1+1'}),
      AIChatMessage(content: 'done'),
    ]);
    final calculator = Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'calculator',
      description: 'calc',
      inputJsonSchema: const {
        'type': 'object',
        'properties': <String, dynamic>{},
      },
      func: (_) async => '{"status":"ok","name":"calculator","data":{}}',
      getInputFromJson: (json) => json,
    );
    var confirmCalls = 0;
    await CancelableLangchainRunner()
        .streamAgent(
          model: model,
          tools: [calculator],
          history: const [],
          input: '1+1',
          systemMessage: ChatMessage.system('test'),
          confirmWrite: (proposal, {cancelled}) async {
            confirmCalls++;
            return const WriteConfirmationOutcome(
              decision: WriteConfirmationDecision.ignored,
              applied: false,
            );
          },
        )
        .toList();
    expect(confirmCalls, 0);
    expect(_messagesText(model), contains('"name":"calculator"'));
  });
}
