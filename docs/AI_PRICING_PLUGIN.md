# 插件计费规则（`ai:pricing`）

插件可以在 `manifest.json` 的 `contributes` 中声明模型计费规则。规则是**声明式数据**，由宿主的计费引擎解释执行，不运行插件脚本，也不会影响真实的模型调用或扣费。

## 快速示例

```json
{
  "schemaVersion": 1,
  "id": "com.example.pricing",
  "version": "1.0.0",
  "name": { "zh-CN": "示例计费规则", "en": "Example pricing" },
  "license": "CC0-1.0",
  "capabilities": ["ai:pricing"],
  "hostApi": 1,
  "contributes": [
    {
      "kind": "ai:pricing",
      "schema": 1,
      "id": "rules",
      "name": { "zh-CN": "示例模型价格", "en": "Example model prices" },
      "rules": [
        {
          "id": "demo-model",
          "name": "Demo model",
          "currency": "USD",
          "match": {
            "models": ["demo-model", "vendor/demo-model"],
            "providerId": "openrouter",
            "protocol": "openai"
          },
          "pricing": {
            "inputPerMillion": 1.0,
            "cacheReadPerMillion": 0.5,
            "cacheWritePerMillion": 1.25,
            "cacheWriteTtlPerMillion": { "5m": 1.25, "1h": 2.0 },
            "outputPerMillion": 4.0,
            "reasoningPerMillion": 4.0
          },
          "contextTiers": [
            {
              "thresholdTokens": 200001,
              "pricing": {
                "inputPerMillion": 2.0,
                "cacheReadPerMillion": 1.0,
                "outputPerMillion": 6.0
              }
            }
          ],
          "timeRules": [
            {
              "name": "Night discount",
              "utcOffsetMinutes": 480,
              "daysOfWeek": [1, 2, 3, 4, 5],
              "startMinute": 1320,
              "endMinute": 360,
              "multiplier": 0.5
            }
          ],
          "priority": 0,
          "sourceUrl": "https://example.test/pricing",
          "checkedAt": "2026-12-22",
          "notes": "示例数据，非真实报价。"
        }
      ]
    }
  ]
}
```

## 规则字段

价格单位统一为 **每百万 Token**，货币为 3–8 位字母代码（如 `USD`、`CNY`）。

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `id` | 否 | 规则 id，在一个贡献内唯一；默认 `rule-<序号>`。允许字母、数字、`_`、`.`、`-`，最长 64。 |
| `name` | 否 | 显示名。 |
| `currency` | 否 | 默认 `USD`。 |
| `match.models` | 是 | 1–32 个精确模型名或 `*` 通配模式，大小写不敏感。模型名带 `vendor/` 前缀时也按最后一段匹配。 |
| `match.providerId` | 否 | 仅匹配指定服务商 id（区分大小写不敏感）。 |
| `match.protocol` | 否 | `openai`、`claude` 或 `gemini`。 |
| `match.hosts` | 否 | 可选，1–16 个服务商 URL 主机名模式（精确或 `*` 通配，大小写不敏感），用于区分同一模型的不同接入渠道，例如 `dashscope.aliyuncs.com`。 |
| `pricing.inputPerMillion` | 是* | 未命中缓存的普通输入价格。 |
| `pricing.cacheReadPerMillion` | 否 | 缓存读取价格；未填时回退到输入价。 |
| `pricing.cacheWritePerMillion` | 否 | 通用缓存写入价格；未填时回退到输入价。 |
| `pricing.cacheWriteTtlPerMillion` | 否 | 按 TTL 分开的缓存写入价格，如 `{"5m": 1.25, "1h": 2.0}`。采集器产生的 TTL 标签有 `5m`、`1h`、`30m`、`12h`、`default`。 |
| `pricing.outputPerMillion` | 是* | 可见输出价格（不含已单独拆出的思考 Token）。 |
| `pricing.reasoningPerMillion` | 否 | 思考/推理 Token 价格；未填时回退到输出价。 |
| `contextTiers` | 否 | 上下文长度阶梯，最多 8 档。每档 `{thresholdTokens, pricing}`，`pricing` 结构与上面相同。 |
| `tierMode` | 否 | `wholeRequest`（默认）：输入 Token 达到阈值后整个请求按该档计价；`progressive`：输入 Token 按各档区间累进，输出与思考使用最高适用档。 |
| `timeRules` | 否 | 时段规则，最多 16 条，按顺序取第一条命中的规则。 |
| `timeRules[].name` | 否 | 时段显示名。 |
| `timeRules[].utcOffsetMinutes` | 否 | 相对 UTC 的分钟偏移，范围 −720..840；北京时间填 `480`。 |
| `timeRules[].daysOfWeek` | 否 | 1=周一 … 7=周日；不填表示每天。 |
| `timeRules[].startMinute` / `endMinute` | 是 | 一天内的分钟数 0..1440，左闭右开；`start > end` 表示跨午夜。 |
| `timeRules[].multiplier` | 否 | 对选中档位的所有价格乘以该系数（>0）。 |
| `timeRules[].pricing` | 否 | 完整替换价表；与 `multiplier` 同时出现时 `pricing` 优先。 |
| `timeRules[].holidays` | 否 | `YYYY-MM-DD` 列表，按规则本地日期排除（例如法定节假日）。 |
| `priority` | 否 | 同来源、同等具体度时的优先级，越大越优先。 |
| `sourceUrl` / `checkedAt` / `notes` | 否 | 来源链接、核对日期、备注，用于追溯。 |

\* `pricing` 中至少要有一个正数价格，否则规则无效。

## 计费口径

一次 AI 调用可能包含多个模型请求（工具调用会多轮请求）。每个请求单独选规则、单独计费，然后汇总到一条调用记录里。

每个请求的 Token 会被归一化为：普通输入、缓存读取、按 TTL 分组的缓存写入、可见输出、思考 Token。各协议的语义：

- **OpenAI 兼容**：`prompt_tokens` 包含缓存读取与缓存写入；`completion_tokens` 包含思考 Token（`completion_tokens_details.reasoning_tokens`）。宿主会拆出未缓存输入、缓存读取、可见输出与思考 Token。
- **DeepSeek**：`prompt_cache_hit_tokens` 视为缓存读取，`prompt_cache_miss_tokens` 视为未缓存输入；其余同上。
- **Anthropic**：`input_tokens` 仅未缓存输入；总输入为 `input_tokens + cache_read_input_tokens + cache_creation_input_tokens`；`cache_creation.ephemeral_5m_input_tokens` / `ephemeral_1h_input_tokens` 对应 `5m` / `1h` 的写入价。`output_tokens` 包含思考 Token（不单独报告时不拆分）。
- **Gemini**：`promptTokenCount` 包含缓存内容，`cachedContentTokenCount` 是缓存读取；`candidatesTokenCount` 不含思考，`thoughtsTokenCount` 单独计费（按思考价，未填回退输出价）。

如果提供商没有返回缓存或思考细项（或流在最后一块到达前被取消），这些 Token 无法细分，只能按普通输入/输出处理。

## 优先级

1. 服务商详情页填写的**自定义价格**（输入/输出两价；缓存读取/写入按输入价、思考按输出价计）。
2. 服务商详情页**手动选择的规则**（`AiProvider.pricingRuleId`）：可在「计费规则」选择器里手动套用任意内置或插件规则，优先于自动匹配；所选规则被移除时自动回退。
3. **自动匹配**：插件规则（同来源内：更具体的匹配优先——`providerId`、接入主机 `hosts`、`protocol`、精确模型名优先于通配；其次 `priority` 大的优先）→ 内置规则（`lib/service/ai/ai_builtin_pricing.dart`）。

自定义价格清空后，会先使用手动选择的规则，否则自动匹配插件或内置规则。

## 手动选择规则

服务商详情页「模型价格」卡片中有「计费规则」选择器：

- **自动匹配**（默认）：按模型名与接入渠道（服务商 URL 主机）自动选择；
- 任意**内置规则**或**插件规则**：保存到该服务商的 `pricingRuleId`，强制套用于该服务商的请求（即使模型名或渠道不匹配）。

优先级为：自定义价格 > 手动选择规则 > 自动匹配。插件被禁用、更新或删除导致所选规则不存在时，会自动回退到自动匹配并在页面上提示；重新选择「自动匹配」会清空 `pricingRuleId`。手动选择同样只影响本地费用估算与展示，不会改变模型调用参数或真实扣费。

## 校验与生命周期

- 声明 `ai:pricing` 贡献点的插件必须在 `capabilities` 中声明 `ai:pricing`（安装级权限，安装页会列出）。
- 一个 `ai:pricing` 贡献点可包含 1–32 条规则；整个 `manifest.json` 不超过 64 KB。
- 规则在安装预览/启用时校验；非法规则（负价、空模型列表、非法 `match.hosts`、非法时间/星期、重复 id 等）会使校验失败并给出错误信息，不会注册任何规则。
- 规则只存在于内存注册表：应用启动时从已启用插件重建；插件禁用、卸载或更新时立即注销/重建，不写入偏好设置。
- 规则只影响费用估算与调用记录展示，不会发起网络请求，也不会修改模型参数或真实扣费。

## 测试与参考

- 解析与计费测试：`test/service/ai/ai_pricing_test.dart`、`test/service/ai/ai_provider_usage_test.dart`
- 插件贡献点测试：`test/service/plugins/ai_pricing_contribution_test.dart`
- 内置规则与来源：`lib/service/ai/ai_builtin_pricing.dart`
- 计费引擎：`lib/service/ai/ai_pricing.dart`
