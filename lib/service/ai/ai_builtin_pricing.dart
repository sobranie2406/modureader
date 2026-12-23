import 'package:modu_reader/service/ai/ai_pricing.dart';

/// Public holidays for mainland China in 2027 (State Council notice
/// 国办发明电〔2026〕10号). DeepSeek's peak window excludes these days.
/// Only 2027 is built in; add later years or use a plugin rule.
const Set<String> _cnHolidays2027 = {
  '2027-01-01',
  '2027-01-02',
  '2027-01-03',
  '2027-02-05',
  '2027-02-06',
  '2027-02-07',
  '2027-02-08',
  '2027-02-09',
  '2027-02-10',
  '2027-02-11',
  '2027-02-12',
  '2027-02-13',
  '2027-04-03',
  '2027-04-04',
  '2027-04-05',
  '2027-05-01',
  '2027-05-02',
  '2027-05-03',
  '2027-05-04',
  '2027-05-05',
  '2027-06-09',
  '2027-09-15',
  '2027-10-01',
  '2027-10-02',
  '2027-10-03',
  '2027-10-04',
  '2027-10-05',
  '2027-10-06',
  '2027-10-07',
};

const String _deepseekSource =
    'https://api-docs.deepseek.com/zh-cn/quick_start/pricing';
const List<String> _bailianHosts = [
  'dashscope.aliyuncs.com',
  'dashscope-intl.aliyuncs.com',
];
const String _claudePricing =
    'https://platform.claude.com/docs/en/about-claude/pricing';
const String _openaiPricing = 'https://developers.openai.com/api/docs/pricing';
const String _geminiPricing = 'https://cloud.google.com/model-garden/pricing';
const String _zhipuPricing = 'https://docs.bigmodel.cn/cn/guide/start/pricing';
const String _qwenPricing =
    'https://www.alibabacloud.com/help/zh/model-studio/model-pricing';

/// DeepSeek peak hours: Beijing time, Monday-Friday, 09:00-12:00 and
/// 14:00-18:00, excluding public holidays. All other times are off-peak and
/// cost half of the peak price. The base table below is the off-peak price.
const List<AiTimeRule> _deepseekPeakRules = [
  AiTimeRule(
    name: 'DeepSeek peak 09:00-12:00',
    utcOffsetMinutes: 480,
    daysOfWeek: {1, 2, 3, 4, 5},
    startMinute: 540,
    endMinute: 720,
    multiplier: 2.0,
    holidays: _cnHolidays2027,
  ),
  AiTimeRule(
    name: 'DeepSeek peak 14:00-18:00',
    utcOffsetMinutes: 480,
    daysOfWeek: {1, 2, 3, 4, 5},
    startMinute: 840,
    endMinute: 1080,
    multiplier: 2.0,
    holidays: _cnHolidays2027,
  ),
];

/// Bailian's DeepSeek peak window. Since 2026-12-18 Bailian aligned its
/// busy hours with the original provider: Beijing working days 09:00-12:00
/// and 14:00-18:00. Every other hour (weekends, make-up working weekends,
/// public holidays and the rest of the day) is off-peak. Prices did not
/// change with the adjustment.
const List<AiTimeRule> _bailianPeakRules = [
  AiTimeRule(
    name: 'Bailian peak 09:00-12:00',
    utcOffsetMinutes: 480,
    daysOfWeek: {1, 2, 3, 4, 5},
    startMinute: 540,
    endMinute: 720,
    multiplier: 2.0,
    holidays: _cnHolidays2027,
  ),
  AiTimeRule(
    name: 'Bailian peak 14:00-18:00',
    utcOffsetMinutes: 480,
    daysOfWeek: {1, 2, 3, 4, 5},
    startMinute: 840,
    endMinute: 1080,
    multiplier: 2.0,
    holidays: _cnHolidays2027,
  ),
];

/// Built-in pricing rules checked against official provider pages on
/// 2026-12-22. Prices are per one million tokens. Only current frontier
/// models are listed here; retired models are intentionally not kept, and
/// anything else falls back to the provider's custom price or a plugin rule.
const List<AiPricingRule> aiBuiltinPricingRules = [
  // DeepSeek (CNY, off-peak base, 2x at weekday peak).
  AiPricingRule(
    id: 'builtin:deepseek-flash',
    name: 'DeepSeek Flash',
    source: AiPricingSource.builtin,
    sourceLabel: 'DeepSeek official',
    currency: 'CNY',
    modelPatterns: [
      'deepseek-flash',
      'deepseek-v4-flash',
      'deepseek-v4-flash-vision-exp',
    ],
    basePricing: AiTokenPricing(
      inputPerMillion: 1.0,
      cacheReadPerMillion: 0.02,
      outputPerMillion: 4.0,
    ),
    timeRules: _deepseekPeakRules,
    sourceUrl: _deepseekSource,
    checkedAt: '2026-12-22',
    notes:
        'Base = off-peak price. Peak (Beijing Mon-Fri 09:00-12:00, 14:00-18:00, '
        'excluding 2027 mainland China public holidays) is 2x. Old model ids '
        'deepseek-v4-flash and deepseek-v4-flash-vision-exp are still served as '
        'Flash and billed at Flash prices.',
  ),
  AiPricingRule(
    id: 'builtin:deepseek-v4-pro',
    name: 'DeepSeek V4 Pro',
    source: AiPricingSource.builtin,
    sourceLabel: 'DeepSeek official',
    currency: 'CNY',
    modelPatterns: ['deepseek-v4-pro'],
    basePricing: AiTokenPricing(
      inputPerMillion: 4.5,
      cacheReadPerMillion: 0.15,
      outputPerMillion: 13.5,
    ),
    timeRules: _deepseekPeakRules,
    sourceUrl: _deepseekSource,
    checkedAt: '2026-12-22',
    notes:
        'Base = off-peak price. Peak is 2x (0.30 cache-hit / 9.0 input / 27.0 '
        'output CNY per million), excluding 2027 mainland China public holidays.',
  ),

  AiPricingRule(
    id: 'builtin:bailian-deepseek-v4.1-flash',
    name: 'Bailian DeepSeek V4.1 Flash',
    source: AiPricingSource.builtin,
    sourceLabel: '阿里云百炼官方',
    currency: 'CNY',
    modelPatterns: ['deepseek-v4.1-flash', 'deepseek-v4.1-flash*'],
    hosts: _bailianHosts,
    basePricing: AiTokenPricing(
      inputPerMillion: 1.0,
      cacheReadPerMillion: 0.02,
      outputPerMillion: 4.0,
    ),
    timeRules: _bailianPeakRules,
    sourceUrl: _qwenPricing,
    checkedAt: '2026-12-23',
    notes:
        'Bailian Beijing price: off-peak input 1, cache hit 0.02, output 4 CNY '
        'per million; peak is 2x: 2 / 0.04 / 8. Since 2026-12-18 Bailian '
        'charges the peak rate only on Beijing working days 09:00-12:00 and '
        '14:00-18:00 (excluding 2027 mainland China public holidays); '
        'weekends, make-up working weekends and all other hours are off-peak.',
  ),
  AiPricingRule(
    id: 'builtin:bailian-deepseek-v4-pro',
    name: 'Bailian DeepSeek V4 Pro',
    source: AiPricingSource.builtin,
    sourceLabel: '阿里云百炼官方',
    currency: 'CNY',
    modelPatterns: ['deepseek-v4-pro'],
    hosts: _bailianHosts,
    basePricing: AiTokenPricing(
      inputPerMillion: 4.5,
      cacheReadPerMillion: 0.45,
      outputPerMillion: 13.5,
    ),
    timeRules: _deepseekPeakRules,
    sourceUrl: _qwenPricing,
    checkedAt: '2026-12-23',
    notes:
        'Bailian Beijing price: off-peak input 4.5, cache hit 0.45, output 13.5 '
        'CNY per million; peak (Beijing weekdays 09:00-12:00 and 14:00-18:00, '
        'excluding 2027 mainland China public holidays) is 2x: 9 / 0.9 / 27. '
        'Weekends and make-up working weekends are off-peak. The cache-hit '
        'price is 3x the official DeepSeek API cache-hit price.',
  ),

  // Anthropic Claude (USD; output price includes thinking tokens).
  AiPricingRule(
    id: 'builtin:claude-fable-5-2',
    name: 'Claude Fable 5.2',
    source: AiPricingSource.builtin,
    sourceLabel: 'Anthropic official',
    currency: 'USD',
    modelPatterns: ['claude-fable-5-2', 'claude-fable-5-2*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 8.0,
      cacheReadPerMillion: 0.20,
      cacheWriteTtlPerMillion: {'5m': 10.0, '1h': 16.0},
      outputPerMillion: 40.0,
    ),
    sourceUrl: _claudePricing,
    checkedAt: '2026-12-22',
    notes:
        r'Input $8, output $40, cache read $0.20, 5-minute cache write $10, '
        r'1-hour cache write $16 per million tokens. Output includes thinking. '
        'Batch API discount is not included.',
  ),
  AiPricingRule(
    id: 'builtin:claude-opus-5-6',
    name: 'Claude Opus 5.6',
    source: AiPricingSource.builtin,
    sourceLabel: 'Anthropic official',
    currency: 'USD',
    modelPatterns: ['claude-opus-5-6', 'claude-opus-5-6*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 4.0,
      cacheReadPerMillion: 0.20,
      cacheWriteTtlPerMillion: {'5m': 5.0, '1h': 8.0},
      outputPerMillion: 20.0,
    ),
    sourceUrl: _claudePricing,
    checkedAt: '2026-12-22',
    notes:
        r'Input $4, output $20, cache read $0.20, 5-minute cache write $5, '
        r'1-hour cache write $8 per million tokens. Output includes thinking. '
        'Batch API discount is not included.',
  ),
  AiPricingRule(
    id: 'builtin:claude-sonnet-5-5',
    name: 'Claude Sonnet 5.5',
    source: AiPricingSource.builtin,
    sourceLabel: 'Anthropic official',
    currency: 'USD',
    modelPatterns: ['claude-sonnet-5-5', 'claude-sonnet-5-5*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 2.0,
      cacheReadPerMillion: 0.10,
      cacheWriteTtlPerMillion: {'5m': 2.50, '1h': 4.0},
      outputPerMillion: 10.0,
    ),
    sourceUrl: _claudePricing,
    checkedAt: '2026-12-22',
    notes:
        r'Input $2, output $10, cache read $0.10, 5-minute cache write $2.50, '
        r'1-hour cache write $4 per million tokens. Output includes thinking. '
        'Batch API discount is not included.',
  ),
  AiPricingRule(
    id: 'builtin:claude-haiku-5-5',
    name: 'Claude Haiku 5.5',
    source: AiPricingSource.builtin,
    sourceLabel: 'Anthropic official',
    currency: 'USD',
    modelPatterns: ['claude-haiku-5-5', 'claude-haiku-5-5*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 0.10,
      cacheReadPerMillion: 0.01,
      cacheWriteTtlPerMillion: {'5m': 0.125, '1h': 0.20},
      outputPerMillion: 0.50,
    ),
    contextTiers: [
      AiContextTier(
        thresholdTokens: 100001,
        pricing: AiTokenPricing(
          inputPerMillion: 0.50,
          cacheReadPerMillion: 0.05,
          cacheWriteTtlPerMillion: {'5m': 0.625, '1h': 1.0},
          outputPerMillion: 2.50,
        ),
      ),
    ],
    sourceUrl: _claudePricing,
    checkedAt: '2026-12-22',
    notes:
        r'Prompts up to 100,000 input tokens: $0.10 input, $0.50 output, '
        r'$0.01 cache read, $0.125 (5m) / $0.20 (1h) cache write. Prompts over '
        r'100,000 input tokens are billed for the whole request at 5x: $0.50 '
        r'input, $2.50 output, $0.05 cache read, $0.625 (5m) / $1 (1h) write.',
  ),

  // OpenAI (USD; standard tier. Long-context rates apply to the whole request
  // once total input, including cached input, exceeds 272,000 tokens).
  AiPricingRule(
    id: 'builtin:gpt-6.3-astra',
    name: 'GPT-6.3 Astra',
    source: AiPricingSource.builtin,
    sourceLabel: 'OpenAI official',
    currency: 'USD',
    modelPatterns: ['gpt-6.3-astra', 'gpt-6.3-astra*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 8.0,
      cacheReadPerMillion: 0.40,
      cacheWritePerMillion: 10.0,
      cacheWriteTtlPerMillion: {'30m': 10.0, '12h': 20.0},
      outputPerMillion: 40.0,
    ),
    contextTiers: [
      AiContextTier(
        thresholdTokens: 272001,
        pricing: AiTokenPricing(
          inputPerMillion: 16.0,
          cacheReadPerMillion: 0.80,
          cacheWritePerMillion: 20.0,
          cacheWriteTtlPerMillion: {'30m': 20.0, '12h': 40.0},
          outputPerMillion: 60.0,
        ),
      ),
    ],
    sourceUrl: _openaiPricing,
    checkedAt: '2026-12-22',
    notes:
        r'Standard short context: $8 input, $40 output, $0.40 cached input, '
        r'$10 (30m) / $20 (12h) cache write per million tokens. Above 272,000 '
        r'input tokens (including cached input) the whole request is billed at '
        r'$16 / $60 / $0.80 / $20 (30m) / $40 (12h). Fast, Flex, Batch and '
        'background discounts are not included.',
  ),
  AiPricingRule(
    id: 'builtin:gpt-6.2-astra',
    name: 'GPT-6.2 Astra',
    source: AiPricingSource.builtin,
    sourceLabel: 'OpenAI official',
    currency: 'USD',
    modelPatterns: ['gpt-6.2-astra', 'gpt-6.2-astra*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 8.0,
      cacheReadPerMillion: 0.40,
      cacheWritePerMillion: 10.0,
      cacheWriteTtlPerMillion: {'30m': 10.0, '12h': 20.0},
      outputPerMillion: 40.0,
    ),
    contextTiers: [
      AiContextTier(
        thresholdTokens: 272001,
        pricing: AiTokenPricing(
          inputPerMillion: 16.0,
          cacheReadPerMillion: 0.80,
          cacheWritePerMillion: 20.0,
          cacheWriteTtlPerMillion: {'30m': 20.0, '12h': 40.0},
          outputPerMillion: 60.0,
        ),
      ),
    ],
    sourceUrl: _openaiPricing,
    checkedAt: '2026-12-22',
    notes:
        r'Same standard rates as GPT-6.3 Astra: $8 input, $40 output, $0.40 '
        r'cached input, $10 (30m) / $20 (12h) cache write; above 272,000 input '
        r'tokens the whole request is $16 / $60 / $0.80 / $20 / $40.',
  ),
  AiPricingRule(
    id: 'builtin:gpt-6.2-sol',
    name: 'GPT-6.2 Sol',
    source: AiPricingSource.builtin,
    sourceLabel: 'OpenAI official',
    currency: 'USD',
    modelPatterns: ['gpt-6.2-sol', 'gpt-6.2-sol*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 2.0,
      cacheReadPerMillion: 0.10,
      cacheWritePerMillion: 2.50,
      cacheWriteTtlPerMillion: {'30m': 2.50, '12h': 5.0},
      outputPerMillion: 10.0,
    ),
    contextTiers: [
      AiContextTier(
        thresholdTokens: 272001,
        pricing: AiTokenPricing(
          inputPerMillion: 4.0,
          cacheReadPerMillion: 0.20,
          cacheWritePerMillion: 5.0,
          cacheWriteTtlPerMillion: {'30m': 5.0, '12h': 10.0},
          outputPerMillion: 15.0,
        ),
      ),
    ],
    sourceUrl: _openaiPricing,
    checkedAt: '2026-12-22',
    notes:
        r'Standard short context: $2 input, $10 output, $0.10 cached input, '
        r'$2.50 (30m) / $5 (12h) cache write. Above 272,000 input tokens the '
        r'whole request is $4 / $15 / $0.20 / $5 (30m) / $10 (12h).',
  ),
  AiPricingRule(
    id: 'builtin:gpt-6-luna',
    name: 'GPT-6 Luna',
    source: AiPricingSource.builtin,
    sourceLabel: 'OpenAI official',
    currency: 'USD',
    modelPatterns: ['gpt-6-luna', 'gpt-6-luna*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 0.10,
      cacheReadPerMillion: 0.01,
      cacheWritePerMillion: 0.125,
      cacheWriteTtlPerMillion: {'30m': 0.125, '12h': 0.25},
      outputPerMillion: 0.50,
    ),
    contextTiers: [
      AiContextTier(
        thresholdTokens: 272001,
        pricing: AiTokenPricing(
          inputPerMillion: 0.20,
          cacheReadPerMillion: 0.02,
          cacheWritePerMillion: 0.25,
          cacheWriteTtlPerMillion: {'30m': 0.25, '12h': 0.50},
          outputPerMillion: 0.75,
        ),
      ),
    ],
    sourceUrl: _openaiPricing,
    checkedAt: '2026-12-22',
    notes:
        r'Standard short context: $0.10 input, $0.50 output, $0.01 cached '
        r'input, $0.125 (30m) / $0.25 (12h) cache write. Above 272,000 input '
        r'tokens the whole request is $0.20 / $0.75 / $0.02 / $0.25 / $0.50.',
  ),

  // Google Gemini 4 (USD, global endpoint. Carbon and Argon doubled their
  // prices on 2026-12-01; Neon and Hydrogen kept their rates).
  AiPricingRule(
    id: 'builtin:gemini-4-argon',
    name: 'Gemini 4 Argon',
    source: AiPricingSource.builtin,
    sourceLabel: 'Google official',
    currency: 'USD',
    modelPatterns: ['gemini-4-argon', 'gemini-4-argon*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 4.0,
      cacheReadPerMillion: 0.20,
      outputPerMillion: 20.0,
    ),
    sourceUrl: _geminiPricing,
    checkedAt: '2026-12-22',
    notes:
        r'Global endpoint since 2026-12-01: $4 input, $20 output (answer and '
        r'reasoning), $0.20 cached input per million tokens. Cache write is not '
        'applicable. Non-global endpoints are 10% higher. Batch and Flex '
        'pricing are not included.',
  ),
  AiPricingRule(
    id: 'builtin:gemini-4-carbon',
    name: 'Gemini 4 Carbon',
    source: AiPricingSource.builtin,
    sourceLabel: 'Google official',
    currency: 'USD',
    modelPatterns: ['gemini-4-carbon', 'gemini-4-carbon*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 4.0,
      cacheReadPerMillion: 0.20,
      outputPerMillion: 20.0,
    ),
    sourceUrl: _geminiPricing,
    checkedAt: '2026-12-22',
    notes:
        r'Global endpoint since 2026-12-01: $4 input, $20 output (answer and '
        r'reasoning), $0.20 cached input per million tokens. Cache write is not '
        'applicable. Non-global endpoints are 10% higher. Batch and Flex '
        'pricing are not included.',
  ),
  AiPricingRule(
    id: 'builtin:gemini-4-neon',
    name: 'Gemini 4 Neon',
    source: AiPricingSource.builtin,
    sourceLabel: 'Google official',
    currency: 'USD',
    modelPatterns: ['gemini-4-neon', 'gemini-4-neon*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 3.0,
      cacheReadPerMillion: 0.15,
      cacheWritePerMillion: 3.75,
      outputPerMillion: 15.0,
    ),
    sourceUrl: _geminiPricing,
    checkedAt: '2026-12-22',
    notes:
        r'Global endpoint: $3 input, $15 output (answer and reasoning), $0.15 '
        r'cached input, $3.75 cache write per million tokens. Non-global '
        r'endpoints are $3.30 / $16.50 / $0.165 / $4.125. Batch and Flex '
        'pricing are not included.',
  ),
  AiPricingRule(
    id: 'builtin:gemini-4-hydrogen',
    name: 'Gemini 4 Hydrogen',
    source: AiPricingSource.builtin,
    sourceLabel: 'Google official',
    currency: 'USD',
    modelPatterns: ['gemini-4-hydrogen', 'gemini-4-hydrogen*'],
    basePricing: AiTokenPricing(
      inputPerMillion: 1.50,
      cacheReadPerMillion: 0.075,
      cacheWritePerMillion: 1.875,
      outputPerMillion: 7.50,
    ),
    sourceUrl: _geminiPricing,
    checkedAt: '2026-12-22',
    notes:
        r'Global endpoint: $1.50 input, $7.50 output (answer and reasoning), '
        r'$0.075 cached input, $1.875 cache write per million tokens. '
        r'Non-global endpoints are $1.65 / $8.25 / $0.0825 / $2.0625. Batch '
        'and Flex pricing are not included.',
  ),

  // Zhipu GLM (CNY; cache storage was free for a limited time at the checked
  // date, so only token prices are modelled).
  AiPricingRule(
    id: 'builtin:glm-5.4',
    name: 'GLM-5.4',
    source: AiPricingSource.builtin,
    sourceLabel: '智谱官方',
    currency: 'CNY',
    modelPatterns: ['glm-5.4'],
    basePricing: AiTokenPricing(
      inputPerMillion: 8.0,
      cacheReadPerMillion: 2.0,
      outputPerMillion: 28.0,
    ),
    sourceUrl: _zhipuPricing,
    checkedAt: '2026-12-22',
    notes:
        'Input 8, output 28, cache hit 2 CNY per million tokens; cache storage '
        'was free for a limited time at the checked date.',
  ),
  AiPricingRule(
    id: 'builtin:glm-5.3',
    name: 'GLM-5.3',
    source: AiPricingSource.builtin,
    sourceLabel: '智谱官方',
    currency: 'CNY',
    modelPatterns: ['glm-5.3'],
    basePricing: AiTokenPricing(
      inputPerMillion: 8.0,
      cacheReadPerMillion: 2.0,
      outputPerMillion: 28.0,
    ),
    sourceUrl: _zhipuPricing,
    checkedAt: '2026-12-22',
    notes:
        'Input 8, output 28, cache hit 2 CNY per million tokens; cache storage '
        'was free for a limited time at the checked date.',
  ),
  AiPricingRule(
    id: 'builtin:glm-5.3-flash',
    name: 'GLM-5.3-Flash',
    source: AiPricingSource.builtin,
    sourceLabel: '智谱官方',
    currency: 'CNY',
    modelPatterns: ['glm-5.3-flash'],
    basePricing: AiTokenPricing(
      inputPerMillion: 0.8,
      cacheReadPerMillion: 0.23,
      outputPerMillion: 2.8,
    ),
    sourceUrl: _zhipuPricing,
    checkedAt: '2026-12-22',
    notes: 'Input 0.8, output 2.8, cache hit 0.23 CNY per million tokens.',
  ),
  AiPricingRule(
    id: 'builtin:glm-5.3-flashx',
    name: 'GLM-5.3-FlashX',
    source: AiPricingSource.builtin,
    sourceLabel: '智谱官方',
    currency: 'CNY',
    modelPatterns: ['glm-5.3-flashx'],
    basePricing: AiTokenPricing(
      inputPerMillion: 2.0,
      cacheReadPerMillion: 0.57,
      outputPerMillion: 7.0,
    ),
    sourceUrl: _zhipuPricing,
    checkedAt: '2026-12-22',
    notes: 'Input 2, output 7, cache hit 0.57 CNY per million tokens.',
  ),

  // Alibaba Cloud Bailian Qwen (USD, Beijing region list price. Cache-hit
  // discounts for the newest models are not modelled because the official
  // page points to the console for their exact cached-token rates).
  AiPricingRule(
    id: 'builtin:qwen4-max',
    name: 'Qwen4-Max',
    source: AiPricingSource.builtin,
    sourceLabel: '阿里云百炼官方',
    currency: 'USD',
    modelPatterns: ['qwen4-max'],
    basePricing: AiTokenPricing(
      inputPerMillion: 1.413,
      outputPerMillion: 4.24,
    ),
    sourceUrl: _qwenPricing,
    checkedAt: '2026-12-22',
    notes:
        r'Beijing region list price: $1.413 input, $4.24 output per million '
        r'tokens. International price is $1.5 / $4.5. Cache-hit and cache-write '
        'discounts are not modelled; cache tokens fall back to the input price.',
  ),
  AiPricingRule(
    id: 'builtin:qwen3.8-max',
    name: 'Qwen3.8-Max',
    source: AiPricingSource.builtin,
    sourceLabel: '阿里云百炼官方',
    currency: 'USD',
    modelPatterns: ['qwen3.8-max'],
    basePricing: AiTokenPricing(
      inputPerMillion: 1.650,
      outputPerMillion: 4.951,
    ),
    sourceUrl: _qwenPricing,
    checkedAt: '2026-12-22',
    notes:
        r'Beijing region list price: $1.650 input, $4.951 output per million '
        r'tokens. International price is $2 / $6. Cache-hit and cache-write '
        'discounts are not modelled; cache tokens fall back to the input price.',
  ),
  AiPricingRule(
    id: 'builtin:qwen3.8-flash',
    name: 'Qwen3.8-Flash',
    source: AiPricingSource.builtin,
    sourceLabel: '阿里云百炼官方',
    currency: 'USD',
    modelPatterns: ['qwen3.8-flash'],
    basePricing: AiTokenPricing(
      inputPerMillion: 0.113,
      outputPerMillion: 0.382,
    ),
    sourceUrl: _qwenPricing,
    checkedAt: '2026-12-22',
    notes:
        r'Beijing region list price: $0.113 input, $0.382 output per million '
        r'tokens. International price is $0.15 / $0.47. Cache-hit and '
        'cache-write discounts are not modelled; cache tokens fall back to the '
        'input price.',
  ),
];
