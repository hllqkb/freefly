# 免费额度管家：额度用完自动换下一家

调研日期：2026-12-17。错误码只采信各家官方文档；每条后面标了来源和核对状态。

- 已核：当天在官方页面上读到原文。
- 探测：当天用一个无效密钥请求了 GET 接口，只看返回的状态码和错误体，没有注册账号，没有发送任何真实密钥。
- 未核：官方页面没写，或者需要真实密钥才能确认。没有用记忆补。

本文没有任何一条经过真实调用验证：写这份文档时没有这几家的密钥。见最后一节。

## 它做什么

任务进行中，规划模型（planner）所在的服务商如果返回“限流”“额度或余额用完”“密钥被拒”，Freefly 不结束任务，而是把同一轮请求改发给下一家备用模型，并告诉你换了。出问题的那家会被放一会儿再试。

只在这三类错误时换。下面这些情况不换，行为和以前一样：

- 模型答错、点错、输出格式不对。
- 400 参数错误、404 模型不存在、5xx 服务器错误、超时、断线（5xx 和断线仍按原来的规则在同一家重试一次）。
- 回复已经开始输出之后才出的错。这时前面的指令可能已经执行，换一家重来会重复执行。

## 配置

`~/.config/freefly/config.toml`：

```toml
provider = "zhipu:glm-4.6v-flash"
# 备用模型，按这个顺序试。不写这一项 = 自动（见下）。写 [] = 关闭。
fallback = ["ark:doubao-seed-2-1-lite-260915", "bailian:qwen3-vl-plus"]
# 限流后多久再试这一家，单位秒，默认 60。服务商返回了更长的 Retry-After 就用它的（最长 1 小时）。
fallback_cooldown_s = 60
```

| 配置项 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `fallback` | 字符串列表 | 不写 = 自动 | 备用规划模型，`服务商:模型`。没有密钥的会被跳过，和 `provider` 相同的会被去掉 |
| `fallback_cooldown_s` | 数字 | `60` | 限流后的冷却时间 |

- 环境变量：`FREEFALL_FALLBACK="ark:...,bailian:..."`（逗号分隔，`off` 关闭）、`FREEFALL_FALLBACK_COOLDOWN_S`。
- 命令行：`freefall serve --fallback "ark:...,bailian:..."`，`--fallback ""` 关闭。
- 当前目录下的 `freefall.toml` 不能设置这两项（和 `provider` 一样：克隆下来的仓库不能决定屏幕发给谁）。

自动（没写 `fallback`）时的备用顺序：智谱、火山方舟、阿里云百炼里有密钥的那几家，各用它的默认视觉模型。

- 硅基流动不会自动加入：它的视觉模型按量计费（见 docs/cn-models.md），要用就写进 `fallback`，或在应用里手动添加。
- OpenAI、Anthropic 等海外服务也不会自动加入，原因相同（收费），可以手动写。
- 规划模型在本机（Ollama 等）或不需要密钥（Claude CLI、ChatGPT 订阅、演示模型）时，不自动加任何备用：屏幕不会因此发给你没选过的公司。
- `serve --only-named-hosted`（Windows、Linux 客户端自带的大脑）下也不自动加。

固定的冷却时间（代码里的常量，`src/freefall/quota.py`）：额度或余额用完 30 分钟，密钥被拒 10 分钟。冷却中的服务商会被直接跳过，下一个任务也一样；冷却结束后从第一家重新试。全部都在冷却时，仍然会试一家，而不是什么都不做。

安全检查（decider）：只有 Freefly 自己配对的那种情况会跟着换，也就是国内服务商当规划模型、安全检查用的是同一家的视觉模型（`structured:<同一家>:<它的视觉模型>`）。换到另一家国内服务商后，安全检查也换成那一家的视觉模型。你自己写了 `decider`，或者安全检查用的是 OpenAI 或本机规则，就不动。

Live 模式的 grounder（`grounder`）不在这次改动里，它和规划模型没有配对关系。

## 状态和余额

`freefall quota` 打印备用顺序和每一家的状态；`freefall quota --json` 给应用用；`freefall quota --test 服务商:模型` 发一条很短的文字请求测试这一家，并把结果记进状态。

状态存在 `~/.freefly/quota.json`（仅本人可读写），每个模型一条：上次成功时间、上次出错时间、出错类型（`rate` 限流、`quota` 额度、`auth` 密钥）、出错信息（脱敏后最多 200 字）、冷却到什么时候。不存密钥、提示词和模型回复。

余额：四家都没有“用模型密钥就能查余额或剩余免费额度”的官方接口，所以 Freefly 只显示状态，不显示余额，也不估算。

| 服务商 | 官方余额接口 | 结论 |
|---|---|---|
| 智谱 | 官方接口列表里没有账户余额或用量接口，只有知识库用量（已核，https://docs.bigmodel.cn/llms.txt ） | 不显示 |
| 硅基流动 | `GET /v1/user/info` 原来返回 `balance`、`chargeBalance`、`totalBalance`。更新公告 2026.08.11：“/user/info 接口已无法适配平台用户账户体系，该 API 将于 2026-08-14（周五）正式停止服务……后续，平台将适时提供账户层面的替代 API”（已核，https://api-docs.siliconflow.cn/docs/release-notes/overview ）。到 2026-12-17 公告页没有替代接口 | 不显示。停服后这个地址实际返回什么：未核 |
| 阿里云百炼 | 只有云账号级的 BssOpenApi `QueryAccountBalance`，要 AccessKey 签名，不能用模型密钥（已核命令参考，https://help.aliyun.com/zh/cli/bssopenapi-cli-reference ；响应字段未核） | 不显示 |
| 火山方舟 | 只有费用中心的 `QueryBalanceAcct`，要 AK/SK 签名，不能用模型密钥（已核，https://www.volcengine.com/docs/6269/1223898 ） | 不显示 |

硅基流动出了替代接口后，在 `src/freefall/quota.py` 的 `BALANCE_VENDORS` 里接上即可，应用和命令行的 `balance` 字段已经留好（现在恒为 `null`）。

## 各家错误码

Freefly 的 OpenAI 兼容适配器会把错误体里的 `code` 接在错误信息后面，例如 `HTTP 429 from open.bigmodel.cn: 您的账户已欠费，请充值后重试 (1113)`，分类就是读这段文字。错误体里的码优先于 HTTP 状态码：智谱的“欠费”也是 429，百炼的“免费额度用完”是 403。没有认识的码时，401 和 403 算密钥被拒，429 算限流。

### 智谱 BigModel

来源：https://docs.bigmodel.cn/cn/faq/api-code （已核）。错误体 `{"error":{"code":"1302","message":"..."}}`，码在 `error.code`。

| 归类 | 码 | HTTP | 官方说明 |
|---|---|---|---|
| 限流 | 1302 | 429 | 您的账户已达到速率限制，请您控制请求频率 |
| 限流 | 1305 | 429 | 该模型当前访问量过大，请您稍后再试 |
| 限流 | 1313 | 429 | 使用模式不符合公平使用策略，请求频率已受限 |
| 额度 | 1113 | 429 | 您的账户已欠费，请充值后重试 |
| 额度 | 1308 | 429 | 已达到使用上限，限额将在某时重置 |
| 额度 | 1309 | 429 | GLM Coding Plan 套餐已到期 |
| 额度 | 1310 | 429 | 已达每周/每月使用上限 |
| 额度 | 1314 | 429 | 企业套餐已失效 |
| 额度 | 1316 到 1321 | 429 | 达到 5 小时或 7 天使用上限且余额不足等 |
| 密钥 | 1000 | 401 | 身份验证失败 |
| 密钥 | 1001 | 401 | Header 中未收到 Authentication 参数 |
| 密钥 | 1003 | 401 | Authentication Token 已过期 |
| 密钥 | 1005 | 401 | 已开启二次认证保护 |
| 密钥 | 1220 | 403 | 您无权访问该接口 |
| 密钥 | 1311 | 429 | 当前订阅套餐暂未开放该模型权限 |
| 密钥 | 1315 | 429 | 该 API Key 仅限企业编程套餐场景使用 |

- 1311 和 1315 归到“密钥”：等多久都不会好，要换密钥或套餐，所以按密钥问题提示。
- 1301（400，内容可能敏感）、1210、1211 等参数和模型错误不触发切换。
- 无效密钥探测 `GET /models`：HTTP 401，`{"error":{"code":"401","message":"令牌已过期或验证不正确"}}`。这个 `401` 不在官方表里，按 HTTP 状态归为密钥。探测。
- 官方另写：流式输出中途异常终止时不返回上述错误码，而是在 `finish_reason` 里给原因（已核）。这种情况回复已经开始，Freefly 不切换。
- 429 响应带不带 `Retry-After`：官方没写，未核。

### 硅基流动 SiliconFlow

来源：https://docs.siliconflow.com/cn/faqs/error-code （已核，和 .cn 是同一套文档）。官方只按 HTTP 状态分类，没有业务码表。错误体的码在顶层 `code`，例如 `{"code":20012,"message":"...","data":null}`。

| 归类 | HTTP | 官方说明 |
|---|---|---|
| 限流 | 429 | 触发 rate limits，看 message 判断是 RPM、RPD、TPM、TPD、IPM、IPD 中的哪一种 |
| 密钥 | 401 | API Key 没有正确设置 |
| 密钥 | 403 | 权限不够，最常见的原因是该模型需要实名认证 |

- 余额不足时返回什么码：官方没写，未核。Freefly 没有为它写专门的码；如果它返回 403，会被归为“密钥不可用”并照样切换，只是提示文字不准。拿到密钥实测后再补。
- 无效密钥探测：HTTP 401，`{"code":30014,"data":null,"message":"Token is invalid."}`。探测；30014 官方页没写。
- 2026.12.10 公告：平台 API Key 有被未授权获取的风险，建议所有存量用户轮换密钥（已核，同上更新公告页）。旧密钥失效后会表现为 401，Freefly 会提示密钥不可用并换到下一家。

### 阿里云百炼

来源：https://help.aliyun.com/zh/model-studio/error-code （已核）。兼容模式的错误体是 `{"error":{"message":"...","type":"...","code":"invalid_api_key"}}`（探测）。

| 归类 | 码 | HTTP | 官方说明 |
|---|---|---|---|
| 额度 | `AllocationQuota.FreeTierOnly` | 403 | The free tier of the model has been exhausted...（开了“免费额度用完即停”且额度用完，或未认证用户免费额度用完） |
| 额度 | 消息 `Free allocated quota exceeded.` | 429 | 免费额度到期或用完，且该模型不支持按量计费 |
| 额度 | `Arrearage` | 页面分节写 400，速查表写 403 | 账号欠费 |
| 限流 | `Throttling.RateQuota`、`LimitRequests`、`limit_requests` | 429 | 调用频率（RPS/RPM）触发限流 |
| 限流 | `Throttling.AllocationQuota`、`insufficient_quota` | 429 | TPS/TPM 触发限流（消息 Allocated quota exceeded） |
| 限流 | `Throttling.BurstRate`、`limit_burst_rate`、`Throttling.Concurrency`、`Throttling` | 429 | 突增、并发、通用限流 |
| 密钥 | `InvalidApiKey`、`invalid_api_key` | 401 | Invalid API-key provided |
| 密钥 | `AccessDenied`、`access_denied` | 403 | 无权访问此模型等 |

- `insufficient_quota` 在百炼是每分钟 token 限流，不是余额用完，所以归为限流；只有消息是 `Free allocated quota exceeded.` 时才归为额度。
- `Arrearage` 的实际 HTTP 状态官方页面两处不一致，未核；Freefly 按码判断，400 和 403 都认。
- 对话接口的 429 带不带 `Retry-After`：未核。

### 火山方舟

来源：https://www.volcengine.com/docs/82379/1299023 （已核）。码在 `error.code`。

| 归类 | 码 | HTTP | 官方说明 |
|---|---|---|---|
| 额度 | `QuotaExceeded` | 429 | has exhausted its free trial quota（免费试用额度用完） |
| 额度 | `SetLimitExceeded` | 429 | 达到“安心体验模式”或接入点设置的用量上限，服务已暂停 |
| 额度 | `AccountOverdueError` | 403 | 当前账号欠费 |
| 额度 | `OperationDenied.ServiceOverdue` | 403 | 账单已逾期 |
| 限流 | `RateLimitExceeded.EndpointRPMExceeded`、`EndpointTPMExceeded` | 429 | 接入点超过 RPM、TPM |
| 限流 | `ModelAccountRpmRateLimitExceeded`、`ModelAccountTpmRateLimitExceeded` | 429 | 模型的 RPM、TPM 超限 |
| 限流 | `AccountRateLimitExceeded`、`ServerOverloaded`、`RequestBurstTooFast` | 429 | 请求过于频繁、服务过载、突增流量保护 |
| 密钥 | `AuthenticationError` | 401 | The API key or AK/SK in the request is missing or invalid |
| 密钥 | `AccessDenied` | 403 | 没有访问该资源的权限 |

- `ModelAccountConcurrentRequestsLimitExceeded`（并发超限，429）没有单独写规则，按 429 归为限流。
- 无效密钥探测 `GET /models`：HTTP 401，`error.code` 为 `AuthenticationError`。探测。
- 429 带不带 `Retry-After`：官方没写，未核。

## 界面

- 设置 > 模型 > 备用模型：首选模型和备用模型按顺序列出，每行有状态点、状态文字和“测试”按钮；备用模型可以用上下箭头调整顺序、移除、从已存密钥的服务商里添加（拖动排序写了，没在真机上试过）；“恢复默认”回到自动。
- 菜单栏窗口：发生切换时显示一行，例如“智谱额度用完，已换到火山方舟”，下一次发请求时消失。
- 手机遥控页：同一句话出现在该任务步骤列表的第一行。
- 数据说明：备用模型会收到屏幕内容，所以它们的公司会列进数据说明；新增一家时会重新请你确认。
- 应用里的备用列表是应用自己管的（启动大脑时用 `--fallback` 传过去），不读配置文件里的 `fallback`；配置文件的 `fallback` 只对手动启动的大脑生效。

协议：大脑在切换时发 `model.switched`（`from`、`to`、`from_name`、`to_name`、`reason`、`text`，可能有 `decider`、`task_id`），`session.created` 多了 `fallback`（备用模型列表）。见 `protocol/freefall-protocol.v1.json`。

## 还没验证的事

这些都要有密钥、发真实请求才能定：

1. 四家在限流、额度用完、欠费时实际返回的状态码和错误体，是否和文档一致。测试里用的错误体是按官方文档写的，不是抓到的真实响应。
2. 硅基流动余额不足时返回什么。
3. 各家的 429 带不带 `Retry-After`。不带时用 `fallback_cooldown_s`。
4. 换到另一家后点击准不准：不同模型的坐标格式不同（智谱和通义是 0 到 1000 的归一化值，豆包按像素处理），代码按模型切换坐标格式，但各家模型的实际效果没测过，见 docs/cn-models.md。
5. 应用界面只做了编译，没有在真机上点过“备用模型”这一节。
6. Windows、Linux 客户端（Rust）只加了事件名，没有显示这条提示，也没有把备用模型的公司列进它们的数据说明；本机没有 cargo，Rust 部分没有编译。
