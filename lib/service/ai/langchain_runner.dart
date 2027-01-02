import 'dart:async';
import 'dart:convert';

import 'package:modu_reader/utils/ai_reasoning_parser.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:modu_reader/service/ai/ai_usage_collector.dart';
import 'package:modu_reader/service/ai/ai_reasoning_echo.dart';
import 'package:modu_reader/service/ai/write_confirmation.dart';
import 'package:langchain/langchain.dart';

class CancelableLangchainRunner {
  static const String thinkTag = '<think/>';
  final _cancellations = <Future<void> Function()>{};
  final _cancelled = Completer<void>();
  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  Future<void> cancel() async {
    if (!_cancelled.isCompleted) _cancelled.complete();
    await Future.wait(_cancellations.toList().map((cancel) => cancel()));
  }

  Stream<String> stream({
    required BaseChatModel model,
    required PromptValue prompt,
    void Function(AiUsageSnapshot usage)? onUsage,
    void Function(AiUsageSnapshot usage)? onRequestUsage,
  }) {
    String thinkBuffer = '';
    String answerBuffer = '';
    bool reasoningDetected = false;
    bool answerPhaseStarted = false;
    StreamSubscription<ChatResult>? subscription;
    Future<void>? cleanup;
    final usage = AiUsageCollector();
    final promptMessages = prompt.toChatMessages();
    final outputBuffer = StringBuffer();
    var requestStarted = false;
    var usageReported = false;

    void reportUsage() {
      if (usageReported) return;
      AiUsageSnapshot? requestSnapshot;
      if (requestStarted) {
        requestSnapshot = usage.finishRequest(
          messages: promptMessages,
          outputText: outputBuffer.toString(),
        );
        requestStarted = false;
      }
      usageReported = true;
      final snapshot = usage.snapshot();
      if (snapshot.requestCount > 0) {
        if (requestSnapshot != null) onRequestUsage?.call(requestSnapshot);
        onUsage?.call(snapshot);
      }
    }

    late StreamController<String> controller;
    Future<void> stop() => cleanup ??= () async {
          reportUsage();
          _cancellations.remove(stop);
          await subscription?.cancel();
          await _closeModel(model);
          if (!controller.isClosed) unawaited(controller.close());
        }();
    controller = StreamController<String>(
      onListen: () {
        _cancellations.add(stop);
        if (isCancelled) {
          unawaited(stop());
          return;
        }
        usage.beginRequest();
        requestStarted = true;
        late final Stream<ChatResult> source;
        try {
          source = model.stream(prompt);
        } catch (error, stackTrace) {
          reportUsage();
          if (!controller.isClosed) {
            controller.addError(error, stackTrace);
            unawaited(controller.close());
          }
          return;
        }
        subscription = source.listen(
          (event) {
            usage.observe(event.usage);
            final rawChunk = event.output.content;
            final reasoningChunk = event.output.reasoningContent;
            outputBuffer
              ..write(rawChunk)
              ..write(reasoningChunk);
            if (rawChunk.isEmpty && reasoningChunk.isEmpty) {
              return;
            }

            if (reasoningChunk.isNotEmpty) {
              reasoningDetected = true;
              thinkBuffer += reasoningChunk;
            }

            var contentChunk = rawChunk;
            if (contentChunk.isNotEmpty && _isThinkChunk(contentChunk)) {
              reasoningDetected = true;
              thinkBuffer += _cleanThinkChunk(contentChunk);
              contentChunk = '';
            }

            if (contentChunk.isNotEmpty) {
              if (reasoningDetected && !answerPhaseStarted) {
                if (contentChunk.trim().isEmpty) {
                  thinkBuffer += contentChunk;
                } else {
                  answerPhaseStarted = true;
                  answerBuffer += contentChunk;
                }
              } else {
                answerBuffer += contentChunk;
              }
            }

            final aggregated = reasoningDetected
                ? composeReasoningEnvelope(
                    answerContent: answerBuffer,
                    reasoningContent: thinkBuffer.trim(),
                  )
                : answerBuffer;

            if (!controller.isClosed) {
              controller.add(aggregated);
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            reportUsage();
            if (!controller.isClosed) {
              controller.addError(error, stackTrace);
            }
          },
          onDone: () {
            reportUsage();
            stop();
          },
          cancelOnError: false,
        );
      },
      onCancel: stop,
    );

    return controller.stream;
  }

  Stream<String> streamAgent({
    required BaseChatModel model,
    required List<Tool> tools,
    required List<ChatMessage> history,
    required String input,
    ChatMessage? systemMessage,
    int maxIterations = 120,
    bool echoReasoning = false,
    ConfirmWriteHandler? confirmWrite,
    void Function(AiUsageSnapshot usage)? onUsage,
    void Function(AiUsageSnapshot usage)? onRequestUsage,
  }) {
    StreamSubscription<ChatResult>? subscription;
    Completer<void>? pendingIteration;
    final stopped = Completer<void>();
    var cancelled = false;
    Future<void>? cleanup;
    late StreamController<String> controller;
    final usage = AiUsageCollector();
    var usageReported = false;
    var requestStarted = false;
    List<ChatMessage> currentPromptMessages = const [];
    List<ToolSpec> currentToolSpecs = const [];
    String currentOutputText = '';

    void finishCurrentRequest() {
      if (!requestStarted) return;
      requestStarted = false;
      final requestSnapshot = usage.finishRequest(
        messages: currentPromptMessages,
        tools: currentToolSpecs,
        includeReasoning: echoReasoning,
        outputText: currentOutputText,
      );
      if (requestSnapshot != null) onRequestUsage?.call(requestSnapshot);
    }

    void reportUsage() {
      if (usageReported) return;
      finishCurrentRequest();
      usageReported = true;
      final snapshot = usage.snapshot();
      if (snapshot.requestCount > 0) {
        onUsage?.call(snapshot);
      }
    }

    Future<void> stop() => cleanup ??= () async {
          cancelled = true;
          stopped.complete();
          reportUsage();
          _cancellations.remove(stop);
          if (pendingIteration?.isCompleted == false) {
            pendingIteration!.complete();
          }
          await subscription?.cancel();
          await _closeModel(model);
          if (!controller.isClosed) unawaited(controller.close());
        }();
    controller = StreamController<String>(onCancel: stop);
    _cancellations.add(stop);

    Future<void>(() async {
      if (isCancelled || cancelled) {
        await stop();
        return;
      }
      final parser = const ToolsAgentOutputParser();
      final toolMap = <String, Tool>{
        for (final tool in tools) tool.name: tool,
        ExceptionTool.toolName: ExceptionTool(),
      };
      final toolSpecs = tools.cast<ToolSpec>().toList(growable: false);
      final steps = <AgentStep>[];
      final timeline = <_ReasoningItem>[];
      // String? pendingThought;
      var iterations = 0;

      void emit() {
        if (cancelled || controller.isClosed) return;
        controller.add(
          _composeAgentPayload(
            timeline: timeline,
          ),
        );
      }

      void appendThinkingChunk(String text) {
        if (timeline.isNotEmpty &&
            timeline.last.type == _ReasoningItemType.think) {
          timeline.last.appendText(text);
        } else {
          timeline.add(_ReasoningItem.think(text));
        }
      }

      void appendReplyChunk(String text) {
        if (timeline.isNotEmpty &&
            timeline.last.type == _ReasoningItemType.reply) {
          timeline.last.appendText(text);
        } else {
          timeline.add(_ReasoningItem.reply(text));
        }
      }

      List<ChatMessage> buildScratchpad() {
        final scratchpad = <ChatMessage>[];
        final seenLogs = <int>{};

        for (final step in steps) {
          for (final logMessage in step.action.messageLog) {
            final key = identityHashCode(logMessage);
            if (seenLogs.add(key)) {
              scratchpad.add(logMessage);
            }
          }

          scratchpad.add(
            ChatMessage.tool(
              toolCallId: step.action.id,
              content: step.observation,
            ),
          );
        }

        return scratchpad;
      }

      List<ChatMessage> buildConversation() {
        return <ChatMessage>[
          if (systemMessage != null) systemMessage,
          ...history,
          ChatMessage.humanText(input),
          ...buildScratchpad(),
        ];
      }

      var streamFailed = false;

      try {
        while (
            iterations < maxIterations && !cancelled && !controller.isClosed) {
          final promptMessages = buildConversation();
          if (promptMessages.isEmpty) {
            throw StateError('Agent prompt messages cannot be empty');
          }

          final prompt = PromptValue.chat(promptMessages);
          final options = model.defaultOptions.copyWith(tools: toolSpecs);

          usage.beginRequest();
          requestStarted = true;
          currentPromptMessages = promptMessages;
          currentToolSpecs = toolSpecs;
          currentOutputText = '';

          ChatResult? aggregated;
          final completer = Completer<void>();
          pendingIteration = completer;
          StreamSubscription<ChatResult> subscribe() =>
              model.stream(prompt, options: options).listen(
                (chunk) {
                  usage.observe(chunk.usage);
                  final normalizedChunk = _normalizeThinkChunk(chunk);

                  aggregated = aggregated == null
                      ? normalizedChunk
                      : aggregated!.concat(normalizedChunk);
                  final output = aggregated!.output;
                  currentOutputText = _outputTextOfAgentMessage(output);
                  final reasoningChunk =
                      normalizedChunk.output.reasoningContent;

                  if (reasoningChunk.isNotEmpty) {
                    appendThinkingChunk(reasoningChunk);
                    emit();
                  }

                  if (output.toolCalls.isEmpty) {
                    final textChunk = normalizedChunk.output.content;
                    if (textChunk.isNotEmpty) {
                      appendReplyChunk(textChunk);
                      emit();
                    }
                  }
                },
                onError: (Object error, StackTrace stack) {
                  streamFailed = true;
                  if (!controller.isClosed) {
                    controller.addError(error, stack);
                  }
                  if (!completer.isCompleted) {
                    completer.completeError(error, stack);
                  }
                },
                onDone: () {
                  subscription = null;
                  if (!completer.isCompleted) {
                    completer.complete();
                  }
                },
                cancelOnError: true,
              );

          subscription = echoReasoning
              ? ReasoningEchoClient.withMessages(promptMessages, subscribe)
              : subscribe();
          try {
            await completer.future;
          } finally {
            if (aggregated != null) {
              currentOutputText = _outputTextOfAgentMessage(aggregated!.output);
            }
            finishCurrentRequest();
          }
          if (cancelled) break;

          if (aggregated == null) {
            throw StateError('Model returned no output');
          }

          final message = aggregated!.output;
          final hydratedMessage = _hydrateToolArguments(message);
          final actions = await parser.parseChatMessage(hydratedMessage);

          // if (message.toolCalls.isNotEmpty || pendingThought != null) {
          //   // pendingThought = null;
          // }

          var shouldStop = false;
          for (final action in actions) {
            if (cancelled) break;
            if (action is AgentFinish) {
              shouldStop = true;
              break;
            }

            final agentAction = action as AgentAction;

            final tool = toolMap[agentAction.tool];
            if (tool == null) {
              throw Exception('Tool ${agentAction.tool} not found');
            }

            final toolStep = _ToolStep(
              action: agentAction,
              status: ToolStepStatus.pending,
            );
            timeline.add(_ReasoningItem.tool(toolStep));
            emit();

            try {
              final inputJson = agentAction.toolInput;
              String? message;
              late final dynamic toolInput;
              try {
                toolInput = tool.getInputFromJson(inputJson);
              } catch (e) {
                message = 'Invalid tool input: $e';
              }
              final observation = message == null
                  ? await tool.invoke(toolInput)
                  : 'Error: $message';
              if (cancelled) break;
              final observationText = observation.toString();
              var modelObservationText = observationText;
              var displayObservationText = observationText;
              final proposal =
                  WriteConfirmationProposal.tryParse(observationText);
              if (proposal != null && proposal.toolName == agentAction.tool) {
                // Show the plan first, then hold the agent until the user
                // allows, rejects, dismisses, or times out the confirmation.
                toolStep.status = ToolStepStatus.success;
                toolStep.output = observationText;
                toolStep.observation = observationText;
                emit();
                final outcome = await _runWriteConfirmation(
                  confirmWrite ?? WriteConfirmationRegistry.handler,
                  proposal,
                  stopped.future,
                );
                if (cancelled) break;
                modelObservationText = jsonEncode({
                  'status': outcome.error == null ? 'ok' : 'error',
                  'name': proposal.toolName,
                  'data': outcome.toData(),
                });
                displayObservationText = jsonEncode({
                  'status': outcome.error == null ? 'ok' : 'error',
                  'name': proposal.toolName,
                  'data': {
                    ...outcome.toData(),
                    'requiresConfirmation': false,
                    'plan': proposal.plan,
                    if (proposal.conflicts.isNotEmpty)
                      'conflicts': proposal.conflicts,
                  },
                });
              }
              toolStep.status = ToolStepStatus.success;
              toolStep.output = displayObservationText;
              toolStep.observation = displayObservationText;
              emit();
              steps.add(
                AgentStep(
                  action: agentAction,
                  observation: modelObservationText,
                ),
              );
            } catch (error) {
              AnxLog.severe(
                  'Tool ${agentAction.tool} execution failed: $error');
              final message = error.toString();
              toolStep.status = ToolStepStatus.failed;
              toolStep.error = message;
              toolStep.observation = message;
              appendReplyChunk('Tool ${agentAction.tool} failed: $message');
              emit();
              shouldStop = true;
              break;
            }

            if (tool.returnDirect) {
              final direct = toolStep.output ?? '';
              appendReplyChunk(direct);
              emit();
              shouldStop = true;
              break;
            }
          }

          if (shouldStop) {
            break;
          }

          iterations += 1;
        }
      } catch (error, stack) {
        if (!cancelled && !controller.isClosed && !streamFailed) {
          controller.addError(error, stack);
        }
      } finally {
        await stop();
      }
    });

    return controller.stream;
  }

  ChatResult _normalizeThinkChunk(ChatResult chunk) {
    final content = _normalizeThinkText(chunk.output.content);
    final reasoningContent = _normalizeThinkText(chunk.output.reasoningContent);
    final output = AIChatMessage(
      content: content,
      reasoningContent: reasoningContent,
      toolCalls: chunk.output.toolCalls,
    );

    return ChatResult(
      output: output,
      usage: chunk.usage,
      id: chunk.id,
      finishReason: chunk.finishReason,
      metadata: chunk.metadata,
    );
  }

  String _normalizeThinkText(String text) {
    if (text.isEmpty || !_isThinkChunk(text)) {
      return text;
    }
    return _cleanThinkChunk(text);
  }

  String _outputTextOfAgentMessage(AIChatMessage message) {
    final buffer = StringBuffer(message.content)
      ..write(message.reasoningContent);
    for (final call in message.toolCalls) {
      buffer
        ..write(call.name)
        ..write(call.argumentsRaw);
    }
    return buffer.toString();
  }

  String _composeAgentPayload({
    required List<_ReasoningItem> timeline,
  }) {
    final buffer = StringBuffer();
    for (final item in timeline) {
      final tag = item.toTag();
      if (tag.isNotEmpty) {
        buffer.write(tag);
      }
    }
    return buffer.toString();
  }

  bool _isThinkChunk(String chunk) {
    return chunk.startsWith(thinkTag);
  }

  String _cleanThinkChunk(String chunk) {
    return chunk.substring(thinkTag.length);
  }

  AIChatMessage _hydrateToolArguments(AIChatMessage message) {
    if (message.toolCalls.isEmpty) {
      return message;
    }

    var mutated = false;
    final enrichedToolCalls = <AIChatMessageToolCall>[];

    for (final toolCall in message.toolCalls) {
      if (toolCall.arguments.isNotEmpty ||
          toolCall.argumentsRaw.trim().isEmpty) {
        enrichedToolCalls.add(toolCall);
        continue;
      }

      try {
        final decoded = jsonDecode(toolCall.argumentsRaw);
        if (decoded is Map<String, dynamic>) {
          enrichedToolCalls.add(
            AIChatMessageToolCall(
              id: toolCall.id,
              name: toolCall.name,
              argumentsRaw: toolCall.argumentsRaw,
              arguments: decoded,
            ),
          );
          mutated = true;
          continue;
        }
      } catch (_) {
        // Keep original tool call if decoding fails.
      }

      enrichedToolCalls.add(toolCall);
    }

    if (!mutated) {
      return message;
    }

    return AIChatMessage(
      content: message.content,
      reasoningContent: message.reasoningContent,
      toolCalls: enrichedToolCalls,
    );
  }

  Future<void> _closeModel(BaseChatModel model) async {
    try {
      model.close();
    } catch (_) {
      // ignore close errors
    }
  }
}

/// Waits for the user's write confirmation, racing it against cancellation.
/// Returns a safe ignored outcome when no handler is registered or the
/// request is cancelled before the user answers.
Future<WriteConfirmationOutcome> _runWriteConfirmation(
  ConfirmWriteHandler? handler,
  WriteConfirmationProposal proposal,
  Future<void> cancelled,
) async {
  if (handler == null) {
    return const WriteConfirmationOutcome(
      decision: WriteConfirmationDecision.ignored,
      applied: false,
      message: 'No confirmation UI is available; the write was not applied.',
    );
  }
  Future<WriteConfirmationOutcome> run() async {
    try {
      return await handler(proposal, cancelled: cancelled);
    } catch (error) {
      return WriteConfirmationOutcome(
        decision: WriteConfirmationDecision.ignored,
        applied: false,
        message: 'The write was not applied.',
        error: error.toString(),
      );
    }
  }

  return Future.any<WriteConfirmationOutcome>([
    run(),
    cancelled.then((_) => const WriteConfirmationOutcome(
          decision: WriteConfirmationDecision.ignored,
          applied: false,
          message: 'The request was cancelled; the write was not applied.',
        )),
  ]);
}

class _ToolStep {
  _ToolStep({
    required this.action,
    required this.status,
  }) : observation = '';

  final AgentAction action;
  ToolStepStatus status;
  String observation;
  String? output;
  String? error;

  AgentStep toAgentStep() =>
      AgentStep(action: action, observation: observation);

  String toTag() {
    String? encode(String? value) {
      if (value == null || value.isEmpty) {
        return null;
      }
      final encoded = base64Encode(utf8.encode(value));
      return _escapeAttr(encoded);
    }

    final buffer = StringBuffer(
      '<tool-step name=\'${_escapeAttr(action.tool)}\' '
      "status='${status.name}'",
    );
    final inputEncoded = encode(jsonEncode(action.toolInput));
    if (inputEncoded != null) {
      buffer.write(" input_b64='$inputEncoded'");
    }
    final outputEncoded = encode(output);
    if (outputEncoded != null) {
      buffer.write(" output_b64='$outputEncoded'");
    }
    final errorEncoded = encode(error);
    if (errorEncoded != null) {
      buffer.write(" error_b64='$errorEncoded'");
    }
    buffer.write('/>');
    return buffer.toString();
  }
}

enum ToolStepStatus { pending, success, failed }

String _escapeAttr(String value) {
  return Uri.encodeComponent(value);
}

enum _ReasoningItemType { think, reply, tool }

class _ReasoningItem {
  _ReasoningItem.think(String text)
      : reply = text,
        toolStep = null,
        type = _ReasoningItemType.think;

  _ReasoningItem.reply(String text)
      : reply = text,
        toolStep = null,
        type = _ReasoningItemType.reply;

  _ReasoningItem.tool(this.toolStep)
      : reply = null,
        type = _ReasoningItemType.tool;

  String? reply;
  final _ToolStep? toolStep;
  final _ReasoningItemType type;

  void appendText(String text) {
    if (type != _ReasoningItemType.reply && type != _ReasoningItemType.think) {
      return;
    }
    reply = (reply ?? '') + text;
  }

  String toTag() {
    switch (type) {
      case _ReasoningItemType.think:
        final text = reply;
        if (text == null || text.isEmpty) {
          return '';
        }
        final encoded = base64Encode(utf8.encode(text));
        return "<think-block text_b64='${_escapeAttr(encoded)}'/>";
      case _ReasoningItemType.reply:
        final text = reply;
        if (text == null || text.isEmpty) {
          return '';
        }
        final encoded = base64Encode(utf8.encode(text));
        return "<reply text_b64='${_escapeAttr(encoded)}'/>";
      case _ReasoningItemType.tool:
        if (toolStep == null) {
          return '';
        }
        return toolStep!.toTag();
    }
  }
}
