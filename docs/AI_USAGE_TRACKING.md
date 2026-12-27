# AI usage records, billing rules and estimated cost

Modu keeps a local record of AI calls and estimates their cost from
per-model pricing rules. Open **Settings → AI settings → AI usage** to review
totals, individual calls and per-request details. Open a provider in
**Settings → AI settings → AI providers**; the **Model pricing** card shows
the rule currently in effect (custom, plugin or built-in) and lets you enter
your own input/output price.

## Replies and live estimates

Use the arrows below a regenerated answer to switch versions. Each version
links to its own usage record when available. Cancelling a retry or losing the
connection leaves the previous answer in history.

In **Settings → AI settings → Cost control**, choose live token counts or
estimated cost. Actual provider usage takes precedence when available.
The built-in estimator can learn from reported counts per model. You can
review and reset this local calibration on the same page.

To use an installed tokenizer, select automatic matching or a specific
vocabulary. The reader loads only the matching vocabulary. It falls back to
the built-in estimate when the model does not match or the file cannot load.
The host reads declarative `.tiktoken` data locally without executing plugin
code. Counts remain approximate because token splitting and chat templates
vary across models.

## What is recorded

Every call made through `aiGenerateStream` is recorded when it finishes,
fails or is cancelled: chat, dictionary lookup, translation, classical
translation, TTS role preprocessing, plugin AI calls and connection tests.
A tool-using answer may make several model requests; they are priced
separately and then combined into one record. `requestCount` shows how many
model requests it made.

Each record stores only metadata:

- start time, duration, provider id and name, protocol, model and purpose;
- prompt, completion and total tokens, whether each side was estimated;
- the token breakdown: uncached input, cache read, cache write and reasoning
  tokens (summed across requests);
- success / cancelled flags;
- the estimated cost and currency, the matched rule name, rule source and its
  human-readable label;
- for each model request: its own token breakdown, whether it was estimated,
  its sent time and its own priced cost (rule, tier, time label and
  multiplier).

Prompts, responses, API keys and endpoint URLs are never written to the usage
log.

## Capturing provider usage

Usage is read from the provider's raw HTTP response stream by
`UsageCaptureClient` (`lib/service/ai/ai_provider_usage.dart`), which
forwards the stream unchanged and parses both SSE (`data:` lines) and plain
JSON responses. This is independent of what the bundled LangChain SDK maps,
so cache and reasoning details are captured even when the SDK drops them.

| Protocol | Fields read | Notes |
| --- | --- | --- |
| OpenAI / OpenAI-compatible (`openai`) | `usage.prompt_tokens`, `completion_tokens`, `total_tokens`; `prompt_tokens_details.cached_tokens`, `prompt_tokens_details.cache_write_tokens` and `cache_write_tokens_details` (`ttl_30m_tokens`, `ttl_12h_tokens`); `completion_tokens_details.reasoning_tokens` | `prompt_tokens` includes cache reads and writes; `completion_tokens` includes reasoning. `stream_options: {"include_usage": true}` makes the last chunk carry the whole-request usage. |
| DeepSeek (`deepseek`) | OpenAI-compatible usage plus `prompt_cache_hit_tokens` / `prompt_cache_miss_tokens` | Hit tokens are treated as cache reads, miss tokens as uncached input. |
| Anthropic (`claude`) | `message_start.message.usage` and `message_delta.usage`: `input_tokens`, `output_tokens`, `cache_read_input_tokens`, `cache_creation_input_tokens`, `cache_creation.ephemeral_5m_input_tokens`, `ephemeral_1h_input_tokens` | `input_tokens` is uncached input only. Total input is `input_tokens + cache_read_input_tokens + cache_creation_input_tokens`. The 5m/1h split maps to the `5m` / `1h` write prices. |
| Gemini (`gemini`) | `usageMetadata.promptTokenCount`, `candidatesTokenCount`, `totalTokenCount`, `cachedContentTokenCount`, `thoughtsTokenCount` | Every streamed chunk is a cumulative snapshot; the latest non-null value wins. `promptTokenCount` includes cached content; `candidatesTokenCount` excludes thinking. |

Normalisation per request:

- **OpenAI**: `uncached = prompt_tokens − cached_tokens − cache_write_tokens`;
  `output = completion_tokens − reasoning_tokens`; the SDK total is kept.
- **Anthropic**: `uncached = input_tokens`; total input adds cache read and
  cache write; reasoning is split out of output only when the provider
  reports it (otherwise `output_tokens` is treated as visible output).
- **Gemini**: `uncached = promptTokenCount − cachedContentTokenCount`;
  `output = candidatesTokenCount`; reasoning = `thoughtsTokenCount`;
  total is `max(totalTokenCount, prompt + candidates + thoughts)`.

If a provider reports no cache or reasoning details, or the stream is
cancelled before the final chunk arrives, those tokens cannot be split and
are priced as ordinary input/output. The raw totals are still recorded.

## Collecting and estimating tokens

1. **Latest non-null wins per field.** Streamed chunks are not summed: OpenAI
   sends one final total, Gemini sends a cumulative value on every chunk, and
   Anthropic sends input tokens first and the output total last. Keeping the
   latest non-null value for each field handles all three without
   double-counting.
2. **Agent requests are summed.** Each tool-driven model request is finalised
   separately, priced separately, then added to the call total.
3. **Provider counts take precedence.** Estimation is only used for what the
   provider did not report:
   - both sides missing → estimate both;
   - one side and `total_tokens` reported → derive the missing side from the
     total;
   - only `total_tokens` reported → split it using the estimated prompt /
     completion ratio and mark both sides as inferred;
   - nothing reported → estimate both sides.

The estimator is deliberately simple and runs offline:

- every CJK character (ideographs, kana, Hangul, CJK punctuation and
  full-width forms) counts as one token;
- other non-whitespace characters use four characters per token, rounded up;
- each message adds 4 tokens and each request adds 3 priming tokens;
- each tool definition adds 8 tokens plus its name, description and JSON
  schema; each emitted tool call adds 6 tokens plus its name and arguments;
- completion estimates use the text and tool calls actually received, so a
  cancelled stream only estimates what arrived.

Records estimated by the heuristic are marked as estimated in the list and
in the details dialog, and `promptEstimated` / `completionEstimated` are
stored separately. Real tokenizers and model-specific rules can differ from
this heuristic; treat the result as an estimate.

## Pricing rules

Prices are per **one million tokens**, in a currency code such as CNY, USD
or EUR. A rule (`AiPricingRule`) matches a request by model name pattern,
optional provider id, optional endpoint host patterns and optional protocol,
and carries a price table plus optional context tiers and time rules.

### Resolution order

For each model request the engine picks the first applicable source:

1. **Custom prices** entered on the provider page (input/output only). Cache
   reads and writes fall back to the input price; reasoning falls back to the
   output price.
2. **A manually selected rule** (`AiProvider.pricingRuleId`): choosing any
   built-in or plugin rule on the provider page applies that rule to the
   provider's requests even if the model or channel would not match it.
3. **Automatic matching**: plugin rules contributed through the `ai:pricing`
   contribution point, then built-in rules in
   `lib/service/ai/ai_builtin_pricing.dart`. More specific matches win:
   `providerId`, endpoint host, `protocol`, exact model name over a wildcard,
   then higher `priority`, then rule id.

Clearing the custom prices makes the provider fall back to the selected rule or
automatic matching. If nothing matches, tokens are recorded without a cost. The
matched rule is chosen per request, so a tool-using answer whose requests span
different prices (for example a peak boundary) is priced correctly.

### Model and channel matching

Model patterns are exact names or `*` wildcards, case-insensitive. A model name
with a `vendor/` prefix also matches against its last segment, so `gpt-6.2-sol`
matches `openai/gpt-6.2-sol`. A rule may also restrict itself to endpoint hosts
(`hosts`, exact or `*` wildcards); this separates channels that serve the same
model id at different prices, such as DeepSeek's official API and Alibaba Cloud
Bailian.

### Manually selecting a rule

The provider detail page has a **Pricing rule** selector. It lists Auto (match
by model and channel) plus every built-in and plugin rule. Choosing a rule
stores its id in `AiProvider.pricingRuleId` and applies it to that provider's
requests. Priority is: custom prices → manually selected rule → automatic
matching. If the selected rule disappears (for example a plugin is disabled),
pricing falls back to automatic matching and the page says so; choosing Auto
clears `pricingRuleId`.

### Price fields

| Field | Meaning | Fallback when omitted |
| --- | --- | --- |
| `inputPerMillion` | uncached input | required* |
| `cacheReadPerMillion` | cache read | `inputPerMillion` |
| `cacheWritePerMillion` | cache write (generic TTL) | `inputPerMillion` |
| `cacheWriteTtlPerMillion` | map of TTL label → price (`5m`, `1h`, `30m`, `12h`, `default`) | `cacheWritePerMillion` → `inputPerMillion` |
| `outputPerMillion` | visible output | required* |
| `reasoningPerMillion` | thinking / reasoning tokens | `outputPerMillion` |

\* A price table needs at least one positive price to be valid.

### Cost formula

```
cost = uncachedInput / 1e6 × input
     + cacheRead / 1e6 × cacheReadPrice
     + Σ cacheWrite(ttl) / 1e6 × cacheWritePrice(ttl)
     + visibleOutput / 1e6 × output
     + reasoning / 1e6 × reasoningPrice
```

All terms use the rule's currency. Costs in different currencies are
summarised separately and never converted. Each record keeps the cost and
rule that applied when it was made, so changing a price later does not
rewrite history.

### Context tiers

A rule may carry up to 8 tiers, each `{thresholdTokens, pricing}`. The tier
is chosen from the request's **total input** (uncached + cache read + cache
write):

- `wholeRequest` (default): the highest tier whose threshold is ≤ total
  input applies to the whole request;
- `progressive`: input tokens are split across the tier bands in order;
  output and reasoning tokens use the highest applicable tier's prices.

### Time rules

Up to 16 time rules per rule; the first match wins. Each has a name, a UTC
offset in minutes (Beijing time is `480`), optional `daysOfWeek` (1 = Monday
… 7 = Sunday), `startMinute` / `endMinute` (minutes of the day, left-closed
right-open; `start > end` means overnight), optional `holidays`
(`YYYY-MM-DD`, matched against the rule's local date) and either a
`multiplier` applied to every price of the selected tier or a complete
replacement `pricing` table (replacement wins when both are given).

## Built-in rules

Checked against the providers' public pricing pages on **2026-12-22**.
Prices are per million tokens. Rules are data in
`lib/service/ai/ai_builtin_pricing.dart`; each carries its `sourceUrl` and
`checkedAt`. Only current frontier models are kept; retired models (GPT-4o
mini, Gemini 2.5, Claude Sonnet 4.6, GLM-5.2, Qwen-Long) are intentionally no
longer built in and fall back to custom prices or plugin rules.

| Rule | Models | Currency | Input | Cache read | Cache write | Output |
| --- | --- | --- | --- | --- | --- | --- |
| DeepSeek Flash | `deepseek-flash`, `deepseek-v4-flash`, `deepseek-v4-flash-vision-exp` | CNY | 1 | 0.02 | — | 4 |
| DeepSeek V4 Pro | `deepseek-v4-pro` | CNY | 4.5 | 0.15 | — | 13.5 |
| Bailian DeepSeek V4.1 Flash | `deepseek-v4.1-flash`, `deepseek-v4.1-flash*` on `dashscope.aliyuncs.com` / `dashscope-intl.aliyuncs.com` | CNY | 1 | 0.02 | — | 4 |
| Bailian DeepSeek V4 Pro | `deepseek-v4-pro` on the same Bailian hosts | CNY | 4.5 | 0.45 | — | 13.5 |
| Claude Fable 5.2 | `claude-fable-5-2`, `claude-fable-5-2*` | USD | 8 | 0.20 | 10 (5m) / 16 (1h) | 40 |
| Claude Opus 5.6 | `claude-opus-5-6`, `claude-opus-5-6*` | USD | 4 | 0.20 | 5 (5m) / 8 (1h) | 20 |
| Claude Sonnet 5.5 | `claude-sonnet-5-5`, `claude-sonnet-5-5*` | USD | 2 | 0.10 | 2.50 (5m) / 4 (1h) | 10 |
| Claude Haiku 5.5 (≤ 100,000 input) | `claude-haiku-5-5`, `claude-haiku-5-5*` | USD | 0.10 | 0.01 | 0.125 (5m) / 0.20 (1h) | 0.50 |
| Claude Haiku 5.5 (> 100,000 input) | same | USD | 0.50 | 0.05 | 0.625 (5m) / 1 (1h) | 2.50 |
| GPT-6.3 Astra (≤ 272,000 input) | `gpt-6.3-astra`, `gpt-6.3-astra*` | USD | 8 | 0.40 | 10 (30m) / 20 (12h) | 40 |
| GPT-6.3 Astra (> 272,000 input) | same | USD | 16 | 0.80 | 20 (30m) / 40 (12h) | 60 |
| GPT-6.2 Astra (≤ 272,000 input) | `gpt-6.2-astra`, `gpt-6.2-astra*` | USD | 8 | 0.40 | 10 (30m) / 20 (12h) | 40 |
| GPT-6.2 Astra (> 272,000 input) | same | USD | 16 | 0.80 | 20 (30m) / 40 (12h) | 60 |
| GPT-6.2 Sol (≤ 272,000 input) | `gpt-6.2-sol`, `gpt-6.2-sol*` | USD | 2 | 0.10 | 2.50 (30m) / 5 (12h) | 10 |
| GPT-6.2 Sol (> 272,000 input) | same | USD | 4 | 0.20 | 5 (30m) / 10 (12h) | 15 |
| GPT-6 Luna (≤ 272,000 input) | `gpt-6-luna`, `gpt-6-luna*` | USD | 0.10 | 0.01 | 0.125 (30m) / 0.25 (12h) | 0.50 |
| GPT-6 Luna (> 272,000 input) | same | USD | 0.20 | 0.02 | 0.25 (30m) / 0.50 (12h) | 0.75 |
| Gemini 4 Argon | `gemini-4-argon`, `gemini-4-argon*` | USD | 4 | 0.20 | — | 20 |
| Gemini 4 Carbon | `gemini-4-carbon`, `gemini-4-carbon*` | USD | 4 | 0.20 | — | 20 |
| Gemini 4 Neon | `gemini-4-neon`, `gemini-4-neon*` | USD | 3 | 0.15 | 3.75 | 15 |
| Gemini 4 Hydrogen | `gemini-4-hydrogen`, `gemini-4-hydrogen*` | USD | 1.50 | 0.075 | 1.875 | 7.50 |
| GLM-5.4 | `glm-5.4` | CNY | 8 | 2 | — | 28 |
| GLM-5.3 | `glm-5.3` | CNY | 8 | 2 | — | 28 |
| GLM-5.3-Flash | `glm-5.3-flash` | CNY | 0.8 | 0.23 | — | 2.8 |
| GLM-5.3-FlashX | `glm-5.3-flashx` | CNY | 2 | 0.57 | — | 7 |
| Qwen4-Max (Beijing) | `qwen4-max` | USD | 1.413 | — | — | 4.24 |
| Qwen3.8-Max (Beijing) | `qwen3.8-max` | USD | 1.650 | — | — | 4.951 |
| Qwen3.8-Flash (Beijing) | `qwen3.8-flash` | USD | 0.113 | — | — | 0.382 |

Notes:

- **DeepSeek** off-peak prices are the base table. A 2.0× time multiplier
  applies on weekdays (Monday–Friday) Beijing time 09:00–12:00 and
  14:00–18:00, excluding the 2027 Chinese public holidays. Only the 2027
  holiday calendar is built in (State Council notice 国办发明电〔2026〕10号);
  the 2026 calendar is no longer bundled. Adjusted working weekends remain
  off-peak. Add later years or rely on a plugin rule.
- **Alibaba Cloud Bailian** rules are scoped to the endpoint hosts
  `dashscope.aliyuncs.com` and `dashscope-intl.aliyuncs.com`, so they win over
  the model-only DeepSeek rules when the provider URL points at Bailian.
  Since 2026-12-18 Bailian aligned its peak window with the original
  provider: the busy rate applies on Beijing working days 09:00–12:00 and
  14:00–18:00 only; weekends, make-up working weekends, public holidays and
  all other hours are off-peak. Prices did not change. Bailian DeepSeek V4.1
  Flash is 1 / 0.02 / 4 CNY off-peak and 2 / 0.04 / 8 at peak; Bailian DeepSeek
  V4 Pro is 4.5 / 0.45 / 13.5 off-peak and 9 / 0.9 / 27 at peak; its cache-hit
  price is 3× DeepSeek's official cache-hit price.
- **Claude Haiku 5.5** uses a `wholeRequest` tier with threshold 100,001:
  prompts over 100,000 input tokens are billed for the whole request at 5×
  the short rate.
- **GPT-6.3 Astra, GPT-6.2 Astra, GPT-6.2 Sol and GPT-6 Luna** use a
  `wholeRequest` tier with threshold 272,001: once total input (including
  cached input) exceeds 272,000 tokens, every input and output token uses the
  long-context rates. OpenAI 30m/12h cache writes are priced by TTL; a generic
  cache write falls back to the 30m price.
- **Claude** and **Gemini** output prices include thinking tokens; a rule
  without `reasoningPerMillion` falls back to the output price, which matches
  those providers.
- **Gemini 4 Argon / Carbon** prices doubled on 2026-12-01 and cache writes
  are not applicable; **Neon / Hydrogen** list cache-write prices. All four
  rules use global-endpoint prices; non-global endpoints are about 10% higher.
- **Qwen** prices are Alibaba Cloud Bailian Beijing-region list prices in USD
  (international prices differ slightly). Cache-hit and cache-write discounts
  for these newest models are not modelled; cache tokens fall back to the
  input price.
- **Zhipu GLM** cache storage was free for a limited time at the checked
  date; only token prices are modelled.
- Providers that only charge for cached input storage per hour (for example
  Anthropic's cache storage duration fee) are not modelled; only cache read
  and write token prices are.
- Prices change. Built-in rules are a snapshot with a checked date, not a
  live feed; enter custom prices or ship a plugin rule to override them.

## Monthly spending budget

**Settings → AI services → Cost control → Monthly spending limit** lets the
user cap estimated AI spending per local calendar month (default off):

- enable the limit, enter an amount, and choose CNY, USD or EUR;
- a reminder appears once per month when spending reaches 80% (configurable
  `aiBudgetWarnPercent`); the progress bar and amount on the setting and the AI
  usage page turn orange from that point and red at the limit;
- when enabled, reaching 100% pauses every `aiGenerateStream` call (chat,
  dictionary, translation, TTS preprocessing, plugin AI calls and connection
  tests) with a short "limit reached" message; turning off "pause at the limit"
  makes it warning-only;
- the limit resets automatically at the start of the next local month, because
  spending is read from the monthly bucket whose key is the local `YYYY-MM` of
  the request's start time; the AI usage page has a matching "This month"
  range filter;
- only spending in the selected currency is counted; other currencies are
  ignored for the limit but shown next to the progress (for example
  "plus $3.20") so a currency mismatch is visible; unpriced calls (cost `null`)
  are not counted (the monthly summary still records them as `unpricedCalls`);
- if the limit is switched on with no amount (or zero), the amount field shows
  a short "Enter an amount" validation message and the limit is not active;
- the check happens before a request starts. Concurrent requests already in
  flight may exceed the limit slightly; this is a local, client-side guard and
  does not restrict other apps using the same API key or change the provider's
  real billing;
- budget preferences are local (not included in AI settings sync or backup).
- clearing the usage history removes details and lifetime totals but keeps the
  monthly buckets, so clearing records does not reset this month's budget
  progress or bypass the limit;
- UI copy is deliberately minimal (title, switches, amount, progress and a
  one-line status); the explanatory details in this document and the code
  comments are not shown in the app.

## Plugin rules

Plugins can contribute declarative pricing rules through the `ai:pricing`
capability and contribution kind. Rules are validated at install/enable time
and kept in memory; they are rebuilt when the app starts from enabled
plugins and removed on disable/uninstall. Plugin rules never call the
network or change real billing. The full JSON format, validation rules and
examples are in `docs/AI_PRICING_PLUGIN.md`.

## Storage

Records live in `<app documents>/ai/ai_usage_log.json`, next to the AI chat
history file. The file is written through a temporary file and rename. The
latest 2,000 records are kept in detail; older details are dropped while the
`lifetime` totals (calls, model requests, tokens, estimated calls, failed
calls, cache read / cache write / reasoning tokens, unpriced calls and cost per
currency) remain cumulative. Monthly buckets keyed by local `YYYY-MM` are kept
for the latest 24 months so budget checks stay accurate after old details are
pruned; older files without buckets rebuild them from the retained details.
Clearing the history removes details and lifetime totals; monthly buckets are
kept so budget progress and the limit stay in force. A corrupt file is copied
to `.corrupt-<timestamp>` before starting empty.

Records written by earlier versions have no `requests` or breakdown fields.
They load with empty per-request details and zero breakdown tokens; their
stored cost and totals are shown as before, and the legacy price fields are
used for the old-style detail lines.

## Limits

- Usage that arrives only in a final chunk that was never received (for
  example, a cancelled OpenAI stream) is estimated; cache and reasoning
  breakdowns cannot be reconstructed in that case.
- OpenAI-compatible providers that do not send cache/reasoning detail fields
  are priced as ordinary input/output.
- Only cache **token** prices are modelled. Batch discounts, service tiers,
  per-hour cache storage fees, taxes, exchange rates and provider-credit
  currencies (for example OpenRouter credits) are not modelled.
- Built-in time rules cover DeepSeek's 2027 peak schedule and the aligned
  Bailian DeepSeek window above; holiday calendars for 2026 and later years
  are not included.
- The monthly budget is a local client-side guard: it only sees calls made
  through `aiGenerateStream` in this app, counts only the selected currency and
  priced calls, may be exceeded slightly by concurrent in-flight requests, and
  does not change provider billing or restrict other apps using the same API
  key. Budget settings are local and are not part of AI settings sync/backup.
- Calls made outside `aiGenerateStream` — model listing, embeddings, OCR,
  online TTS, WebDAV and similar services — are not recorded.
- Records are local only; they are not synced to WebDAV or included in
  exports.
- The new settings text falls back to Chinese or English; the 15-language
  catalog has not been extended for it yet.

## Implementation and tests

- Pricing engine and plugin JSON parsing: `lib/service/ai/ai_pricing.dart`
- Built-in rules and sources: `lib/service/ai/ai_builtin_pricing.dart`
- Provider usage capture and normalisation:
  `lib/service/ai/ai_provider_usage.dart`
- Collection and estimation: `lib/service/ai/ai_usage_collector.dart`,
  `lib/service/ai/ai_usage_estimator.dart`
- Records, cost and totals: `lib/service/ai/ai_usage_record.dart`
- Storage: `lib/service/ai/ai_usage_store.dart`
- Budget evaluation: `lib/service/ai/ai_budget.dart`
- Provider hook and recording: `lib/service/ai/langchain_runner.dart`,
  `lib/service/ai/langchain_registry.dart`, `lib/service/ai/index.dart`
- Plugin contribution and registry:
  `lib/service/plugins/handlers/ai_pricing_handler.dart`,
  `lib/service/ai/ai_pricing_registry.dart`
- Settings UI: `lib/page/settings_page/ai_usage_page.dart`,
  `lib/page/settings_page/ai_provider_detail_page.dart`
- Tests: `test/service/ai/ai_pricing_test.dart`,
  `test/service/ai/ai_provider_usage_test.dart`,
  `test/service/ai/ai_usage_test.dart`,
  `test/service/ai/ai_usage_store_test.dart`,
  `test/service/ai/ai_usage_integration_test.dart`,
  `test/service/ai/ai_budget_test.dart`,
  `test/service/plugins/ai_pricing_contribution_test.dart`,
  `test/widgets/ai_usage_page_test.dart`,
  `test/widgets/settings/ai_pricing_setting_test.dart`,
  `test/widgets/settings/ai_budget_setting_test.dart`

Tests use synthetic prompts and mocked HTTP responses; no live provider or
real key is used.
