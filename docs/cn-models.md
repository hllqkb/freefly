# 国内模型调研与默认配置

调研日期：2026-12-17。只采信各家官方文档和价格页；每条事实后面标了来源和核对状态。

- 已核：当天在官方页面上读到原文。
- 探测：当天用一个无效密钥请求了接口，只看返回码，没有注册任何账号。
- 未核：官方页面没写清，或页面读不出来。没有用记忆补。

本文没有任何一条经过真实调用验证：写这份文档时没有这几家的密钥。见最后一节“还没验证的事”。

## 结论

| 用途 | 默认 | 为什么 |
|---|---|---|
| 看屏幕出指令（planner） | 智谱 `zhipu:glm-4.6v-flash` | 官方标注免费的视觉模型，不是限时额度；OpenAI 兼容；国内直连 |
| 安全检查（decider） | `structured:zhipu:glm-4.6v-flash` | 安全检查要看最新一帧截图，所以用同一个免费视觉模型，不用纯文本模型；只多一次调用，不多一家公司 |
| 语音转文字（中文） | 硅基流动 `siliconflow:FunAudioLLM/SenseVoiceSmall` | 价格页标注免费；OpenAI 兼容的 `/audio/transcriptions` |
| 语音不出本机 | 本机 Whisper（`whisper:small` / `whisper:turbo`） | 已内置，支持中文，下载一次后不联网 |

新用户最少只要一个智谱密钥就能用（打字下指令）。要用语音，再加一个硅基流动密钥，或在“设置 > 语音”里下载本机 Whisper 模型。

## 对照表

| 服务商 | 模型 | 免费额度 | 要不要实名 | OpenAI 兼容 | 视觉 |
|---|---|---|---|---|---|
| 智谱 BigModel | `glm-4.6v-flash` | 免费模型，页面没写总量上限（已核）；并发和频率限制未核 | 未核（官方文档没提） | 是 | 是 |
| 智谱 BigModel | `glm-4.1v-thinking-flash` | 免费模型（已核） | 未核 | 是 | 是，但一定先思考，首条指令慢，没选它 |
| 智谱 BigModel | `glm-4.7-flash`、`glm-4.5-flash`、`glm-4-flash-250414` | 免费文本模型（已核） | 未核 | 是 | 否 |
| 智谱 BigModel | `glm-asr-2512`（语音识别） | 不免费；`glm-asr` 页面写 0.06 元/分钟（已核），`glm-asr-2512` 的价格页读不出来（未核） | 未核 | 是（`/audio/transcriptions`） | 不适用 |
| 硅基流动 SiliconFlow | `FunAudioLLM/SenseVoiceSmall`（语音识别） | 价格页标注免费（已核）；频率限制未核 | 未核 | 是（`/audio/transcriptions`） | 不适用 |
| 硅基流动 SiliconFlow | `Qwen/Qwen3-VL-32B-Instruct` | 不免费：输入 1 元、输出 4 元每百万 token（已核）。价格页上没看到免费的通用视觉模型（列表有折叠，未核全） | 未核 | 是 | 是 |
| 硅基流动 SiliconFlow | `THUDM/GLM-Z1-9B-0414` 等 | 价格页标注免费的文本模型（已核） | 未核 | 是 | 否 |
| 阿里云百炼 | `qwen3-vl-plus` | 新用户每个模型通常 100 万 token，90 天有效，只限华北2（北京）地域（已核）。这个模型在不在发放范围里未核 | 要：“未完成实名认证不发放免费额度”（已核） | 是（兼容模式） | 是 |
| 火山方舟 | `doubao-seed-2-1-lite-260915` | 新用户注册即有免费推理额度，每个模型单独算；页面例子用的是 50 万 token，没写每个模型的实际数字和有效期（已核）。是否覆盖这个模型未核 | 领额度不用；额度用完后继续用才要实名并开通（已核） | 是 | 是（模型列表里列为支持图像输入和 GUI 任务，已核） |
| 月之暗面 Kimi | `kimi-k3` 等 | 按量计费，没看到免费额度（已核价格页说明；价格表读不出来） | 未核 | 是 | 未核 |
| 魔搭 ModelScope API-Inference | `OpenGVLab/InternVL3_5-241B-A28B`、`PaddlePaddle/ERNIE-4.5-VL-28B-A3B-PT` 等 | 未核 | 未核 | 是（`https://api-inference.modelscope.cn/v1`，探测：`/models` 当天列出 43 个模型） | 有（按模型名判断，未核） |
| 本机 Whisper | `whisper:small`（250 MB）、`whisper:turbo`（1.1 GB） | 免费，不联网 | 不用 | 不适用 | 不适用 |

没放进应用的：Kimi（没有免费额度，K2 系列年底下线、模型名在变）、魔搭（`/models` 不验密钥，应用里没法在保存前检查密钥；免费次数未核）。两家都可以用 `openai-compatible:<模型>` 加 `[base_urls]` 手动接。

## 各家细节和来源

### 智谱 BigModel（默认）

- 免费模型清单：`GLM-4.6V-Flash`、`GLM-4.1V-Thinking-Flash`（视觉），`GLM-4.7-Flash`、`GLM-4.5-Flash`、`GLM-4-Flash-250414`（文本）。已核，https://docs.bigmodel.cn/cn/guide/start/model-overview
- `glm-4.6v-flash`：“GLM-4.6V-Flash 是 GLM-4.6V 的免费版本”，上下文 128K，支持流式，图片可以传 URL 或 Base64。已核，https://docs.bigmodel.cn/cn/guide/models/free/glm-4.6v-flash
- 接口：`POST https://open.bigmodel.cn/api/paas/v4/chat/completions`。`thinking` 默认 `enabled`，只有 GLM-4.5 及以上支持这个参数，所以预设里固定发 `{"thinking": {"type": "disabled"}}`，否则首条指令前要先等思考。`temperature` 范围 [0, 1]。图片每张 5 MB 以下，jpg / png / jpeg。已核，https://docs.bigmodel.cn/api-reference/模型-api/对话补全
- 语音识别 `glm-asr-2512`：`POST https://open.bigmodel.cn/api/paas/v4/audio/transcriptions`，multipart，文件 25 MB 以内、音频 30 秒以内。已核，https://docs.bigmodel.cn/cn/guide/models/sound-and-video/glm-asr-2512 。因为收费，默认不用；要用就写 `stt = "zhipu:"`，超过 30 秒的录音不会上传。
- 限流错误码：1302 账户达到速率限制，1305 模型访问量过大，1113 账户欠费。已核，https://docs.bigmodel.cn/cn/faq/api-code
- 密钥：https://bigmodel.cn/usercenter/proj-mgmt/apikeys （已核，快速开始页）。环境变量 `ZHIPU_API_KEY`。
- `GET /models` 对无效密钥返回 401。探测。

### 硅基流动 SiliconFlow

- 价格页当天标注免费的：`FunAudioLLM/SenseVoiceSmall`（语音）、`THUDM/GLM-Z1-9B-0414`、`tencent/Hunyuan-MT-7B`、`PaddlePaddle/PaddleOCR-VL-1.5`，以及几个向量和重排模型。已核，https://siliconflow.cn/pricing
- 语音识别接口：`POST https://api.siliconflow.cn/v1/audio/transcriptions`，返回 JSON 的 `text` 字段。来源是搜索结果里的官方 API 参考摘要，中文文档页当天打不开（404）。未核。
- 视觉模型：`Qwen/Qwen3-VL-32B-Instruct`，输入 1 元、输出 4 元每百万 token，上下文 262,144。已核，https://siliconflow.cn/models/Qwen%2FQwen3-VL-32B-Instruct 。图片用 `data:image/jpeg;base64,...`。已核，https://docs.siliconflow.cn/cn/userguide/capabilities/vision
- 密钥：https://cloud.siliconflow.cn/account/ak 。环境变量 `SILICONFLOW_API_KEY`。
- `GET /models` 对无效密钥返回 401。探测。

### 阿里云百炼

- 新人免费额度：“每个模型均有独立的免费额度（通常为 100 万 Token）”，有效期 90 天，“仅华北2（北京）地域模型享有免费额度”，“未完成实名认证不发放免费额度”。可以按模型打开“免费额度用完即停”，默认是关的，关着时用完会按量扣费。已核，https://help.aliyun.com/zh/model-studio/new-free-quota
- 视觉模型：`qwen3-vl-plus`，思考默认关闭；图片支持 Base64 data URL。已核，https://help.aliyun.com/zh/model-studio/vision
- 兼容模式地址：预设用 `https://dashscope.aliyuncs.com/compatible-mode/v1`（探测：`/models` 对无效密钥返回 401）。视觉文档当天的示例写的是 `https://{WorkspaceId}.cn-beijing.maas.aliyuncs.com/compatible-mode/v1`。旧地址还是不是官方推荐的写法，未核；不通就在配置里写 `[base_urls] bailian = "..."`。
- 语音识别走不走兼容模式：未核，所以预设没配语音模型。
- 密钥：https://bailian.console.aliyun.com/?tab=model#/api-key 。环境变量 `DASHSCOPE_API_KEY`。

### 火山方舟

- 免费推理额度：注册火山引擎账号即有，不同模型分别计算；“免费额度耗尽，调用将会失败”，继续用要“进行实名认证并手动开通对应的模型推理服务”；“安心体验模式”下只消耗赠送额度。页面更新时间 2026-12-10。已核，https://docs.volcengine.com/docs/82379/1399514
- 模型：`model` 字段直接填 Model ID。支持图像输入的推荐模型有 `doubao-seed-2-2-turbo-261215`、`doubao-seed-2-1-pro-260915`、`doubao-seed-2-1-lite-260915` 等。已核，https://docs.volcengine.com/docs/82379/1330310 和 https://docs.volcengine.com/docs/82379/1399008 。各模型价格未核，预设选了 lite。
- 接口：`https://ark.cn-beijing.volces.com/api/v3`。`thinking.type` 可以是 `enabled` 或 `disabled`，各模型默认值不同，所以预设固定发 `disabled`；支持 `stream_options.include_usage`。已核，https://docs.volcengine.com/docs/82379/1494384
- 密钥：https://ark.volcengine.com/region:cn-beijing/apikey （已核）。环境变量 `ARK_API_KEY`。

### 月之暗面 Kimi

- “按量计费”，价格页只写了文件接口限时免费；K2 系列年底下线。已核，https://platform.kimi.com/docs/pricing/chat 。有没有新用户赠金、哪些模型看图：未核。

### 本机语音

- 已内置四个本机语音模型（`src/freefall/audio/local_speech.py`）。能识别中文的是 `whisper:small` 和 `whisper:turbo`；`parakeet:v3` 只支持欧洲语言，应用里现在标的“推荐”是它，对中文用户不合适。
- 其他没接入的本机方案：sherpa-onnx 跑 SenseVoice（https://github.com/k2-fsa/sherpa-onnx ）、FunASR（https://github.com/modelscope/FunASR ）、whisper.cpp（https://github.com/ggml-org/whisper.cpp ）。

## 代码里怎么接的

四家都是现有的 OpenAI 兼容 provider 加一条预设（`src/freefall/config.py` 的 `CN_PRESETS`），没有新的 provider 类。

| 写法 | 地址 | 密钥变量 | 默认视觉模型 | 语音模型 |
|---|---|---|---|---|
| `zhipu:<模型>` | `https://open.bigmodel.cn/api/paas/v4` | `ZHIPU_API_KEY` | `glm-4.6v-flash` | `glm-asr-2512`（收费，要点名才用） |
| `siliconflow:<模型>` | `https://api.siliconflow.cn/v1` | `SILICONFLOW_API_KEY` | `Qwen/Qwen3-VL-32B-Instruct` | `FunAudioLLM/SenseVoiceSmall` |
| `bailian:<模型>` | `https://dashscope.aliyuncs.com/compatible-mode/v1` | `DASHSCOPE_API_KEY` | `qwen3-vl-plus` | 无 |
| `ark:<模型>` | `https://ark.cn-beijing.volces.com/api/v3` | `ARK_API_KEY` | `doubao-seed-2-1-lite-260915` | 无 |

默认行为：

- 没配置时 planner 是 `zhipu:glm-4.6v-flash`。没有 `ZHIPU_API_KEY` 时不会改用别家，只提示缺密钥。
- 安全检查和语音的内置默认值没动（OpenAI）。用国内 planner 且有它的密钥时，缺密钥的那两项会自动换成国内免费的：安全检查换成 `structured:<同一家>:<它的视觉模型>`；语音在有 `SILICONFLOW_API_KEY` 时换成 SenseVoice，没有就保持关闭并提示两条免费路。不会自动用收费的语音模型。
- 存了 OpenAI 密钥的用户，安全检查和语音仍然走 OpenAI，和改之前一样。
- 应用里国内四家排在最前，引导页单独一行；每家下面写了拿密钥的链接。存了硅基流动密钥，披露里就会写上硅基流动。

手动指定的例子（`~/.config/freefly/config.toml`）：

```toml
provider = "bailian:qwen3-vl-plus"
decider = "structured:zhipu:glm-4.6v-flash"
stt = "siliconflow:FunAudioLLM/SenseVoiceSmall"
stt_language = "zh"
```

## 还没验证的事

这些都要有密钥、发真实请求才能定：

1. `glm-4.6v-flash` 能不能稳定按格式输出指令行、点得准不准。坐标按 0 到 1000 的归一化值处理，依据是智谱开源仓库 README 对 GLM-4.1V / 4.5V / 4.6V 的说明（“normalized by the image width (for x) or height (for y) and scaled by 1000”，已核，https://github.com/zai-org/GLM-V ）；README 没单独提 Flash 版。点不准就在配置里写 `coordinate_space = "pixels"` 再试。
2. `glm-4.6v-flash` 当安全检查用时，能不能在 2.5 秒内返回合法 JSON。超时或出错会退回离线规则检查；返回的 JSON 不合格会变成每步都问。不行就写 `decider = "local"`。
3. 智谱免费模型的并发和频率限制：planner 和安全检查同时调用会不会撞限流（错误码 1302、1305）。
4. 智谱和硅基流动接不接受请求里的 `stream_options: {"include_usage": true}`（智谱文档里的字段名是 `chunk_include_usage`）。
5. 硅基流动 SenseVoice 的返回是不是 `{"text": ...}`，中文口语指令的准确率。
6. 百炼旧的兼容模式地址能不能调通，`qwen3-vl-plus` 在不在新人免费额度里。
7. 方舟的 `doubao-seed-2-1-lite-260915` 在不在免费额度里、坐标格式、关闭思考后是否生效。
8. 各家要不要实名才能创建密钥或调用免费模型（只核到了百炼要、方舟领额度不用）。
