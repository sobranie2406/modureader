import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/service/ai/ai_estimate_calibrator.dart';

AiCalibrationSample _sample({
  String provider = 'deepseek',
  String protocol = 'openai',
  String model = 'deepseek-flash',
  int prompt = 1000,
  int completion = 40,
  int reasoning = 10,
  int cacheRead = 0,
  int baseInput = 1000,
  int baseReply = 40,
  int baseReasoning = 10,
  int previousPrompt = 0,
  int timestamp = 1000000,
  bool promptEstimated = false,
  bool completionEstimated = false,
}) =>
    AiCalibrationSample(
      providerId: provider,
      protocol: protocol,
      model: model,
      promptTokens: prompt,
      completionTokens: completion,
      reasoningTokens: reasoning,
      cacheReadTokens: cacheRead,
      baseInputTokens: baseInput,
      baseReplyTokens: baseReply,
      baseReasoningTokens: baseReasoning,
      previousPromptTokens: previousPrompt,
      timestamp: timestamp,
      promptEstimated: promptEstimated,
      completionEstimated: completionEstimated,
    );

const _provider = 'deepseek';
const _protocol = 'openai';
const _model = 'deepseek-flash';

void main() {
  test('without samples the heuristic is returned unchanged', () {
    final c = AiEstimateCalibrator.inMemory();
    expect(
        c.estimateInputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 1000),
        1000);
    expect(
        c.estimateOutputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 100),
        100);
    expect(
        c.cacheHitTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            currentInputTokens: 1000),
        0);
  });

  test('learns ratios per model and blends them by confidence', () async {
    final c = AiEstimateCalibrator.inMemory();
    await c.learn(
        _sample(baseReply: 40, completion: 80, reasoning: 0, baseReasoning: 0));
    expect(
        c.estimateOutputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 120),
        140);
    expect(
        c.estimateOutputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: 'other-model',
            baseTokens: 120),
        120);
    expect(c.bucketCount, 1);
  });

  test('estimated calls never train the model', () async {
    final c = AiEstimateCalibrator.inMemory();
    await c.learn(_sample(promptEstimated: true, completionEstimated: true));
    expect(c.bucketCount, 0);
    expect(
        c.estimateInputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 500),
        500);
  });

  test('cache hit reuses the previous prefix and learns observed hit rates',
      () async {
    final c = AiEstimateCalibrator.inMemory();
    expect(
        c.cacheHitTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            currentInputTokens: 1000),
        0);
    await c.learn(_sample(prompt: 1000, cacheRead: 0, previousPrompt: 0));
    expect(
        c.cacheHitTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            currentInputTokens: 1300),
        1000);
    await c.learn(_sample(
        prompt: 1400,
        cacheRead: 900,
        previousPrompt: 1000,
        timestamp: 2000000));
    expect(
        c.cacheHitTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            currentInputTokens: 1500,
            now: DateTime.fromMillisecondsSinceEpoch(2000000 + 60000)),
        1260);
    final stale = c.cacheHitTokens(
        providerId: _provider,
        protocol: _protocol,
        model: _model,
        currentInputTokens: 1500,
        now: DateTime.fromMillisecondsSinceEpoch(2000000 + 60 * 60 * 1000));
    expect(stale, lessThan(1260));
    expect(stale, greaterThan(0));
  });

  test('buckets persist and reload from disk', () async {
    final directory = Directory.systemTemp.createTempSync('modu-calibration-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/calibration.json');
    final first = AiEstimateCalibrator(fileProvider: () async => file);
    await first.learn(
        _sample(baseReply: 40, completion: 80, reasoning: 0, baseReasoning: 0));
    final second = AiEstimateCalibrator(fileProvider: () async => file);
    await second.ensureLoaded();
    expect(second.bucketCount, 1);
    expect(
        second.estimateOutputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 120),
        140);
  });
}
