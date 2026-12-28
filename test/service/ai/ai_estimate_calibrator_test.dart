import 'dart:convert';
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
  bool inputFromTokenizer = false,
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
      inputFromTokenizer: inputFromTokenizer,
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

  test('tokenizer counts never train the input ratio', () async {
    final c = AiEstimateCalibrator.inMemory();
    await c.learn(_sample(
      prompt: 3000,
      baseInput: 1000,
      inputFromTokenizer: true,
    ));
    expect(
        c.estimateInputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 1000),
        1000);
  });

  test('legacy input ratios are dropped when calibration data loads',
      () async {
    final directory =
        Directory.systemTemp.createTempSync('modu-calibration-legacy-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/calibration.json');
    await file.writeAsString(jsonEncode({
      'version': 1,
      'buckets': {
        'deepseek|openai|deepseek-flash': {
          'samples': 8,
          'inputRatio': 3.172,
          'outputRatio': 0.74,
          'cacheHitRatio': 0.97,
          'lastPromptTokens': 9255,
          'lastCacheAt': 2000000,
        },
      },
    }));
    final c = AiEstimateCalibrator(fileProvider: () async => file);
    await c.ensureLoaded();
    expect(
        c.estimateInputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 1000),
        1000);
    // Other learned ratios and the cache prefix stay valid.
    expect(
        c.estimateOutputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 100),
        lessThan(100));
    expect(
        c.lastPromptTokens(
            providerId: _provider, protocol: _protocol, model: _model),
        9255);
  });

  test('complete heuristic baselines learn the input ratio again', () async {
    final c = AiEstimateCalibrator.inMemory();
    await c.learn(_sample(prompt: 1200, baseInput: 1000));
    // One sample is blended by its confidence (1 / 6): 1000 + 200 / 6.
    expect(
        c.estimateInputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 1000),
        1033);
  });

  test('exact tokenizer input bypasses a learned input ratio', () async {
    final c = AiEstimateCalibrator.inMemory();
    for (var i = 0; i < 6; i++) {
      await c.learn(_sample(prompt: 3900, baseInput: 1000, timestamp: i));
    }
    expect(
        c.estimateInputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 1000),
        greaterThan(2000));
    expect(
        c.estimateRequestInputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 1000,
            exactTokens: 1000),
        1000);
    expect(
        c.estimateRequestInputTokens(
            providerId: _provider,
            protocol: _protocol,
            model: _model,
            baseTokens: 1000),
        greaterThan(2000));
  });
}
