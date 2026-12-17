<p align="center">
  <img src="docs/assets/hero.svg" alt="自由飞 Freefly：对 Mac 说一句话，它替你点击和打字" width="100%">
</p>

<p align="center">
  <b>对 Mac 说一句话，它自己动鼠标键盘把事办了。</b><br>
  开源的 macOS 语音加屏幕助手：不用账号，模型自己选，中文界面。
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: MIT" src="docs/assets/badge-license.svg"></a>
  <img alt="平台：macOS 14 以上，Apple 芯片" src="docs/assets/badge-platform.svg">
  <img alt="界面：简体中文" src="docs/assets/badge-ui.svg">
  <img alt="发布版本：即将发布" src="docs/assets/badge-release.svg">
</p>

<p align="center">简体中文 · <a href="README.en.md">English</a></p>

---

## 这是什么

自由飞（Freefly）看着你的屏幕，听你说话，替你点击和打字。比如说一句「在浏览器里搜一下上海明天的天气」，它自己找到浏览器、点开、把字打进去。

同类产品已经有了：OpenAI 的 Skydive、豆包电脑版都能替你操作电脑，豆包还能手机遥控、有免费版。自由飞和它们不一样的地方是这几条：

- **开源**：MIT，代码都在这里，能自己改。
- **不用账号**：软件本身不用注册登录。
- **模型自己选**：接哪家由你定，也可以用本机模型，截图不出电脑。
- **遥控只走自己的网络**：手机和 Mac 在同一个局域网里直连，不经过任何服务器。
- **敏感动作默认先确认**：发送、删除、付款、输入密码之前先问你。

> 还在开发中，没有发布版本，现在只能从源码装。
>
> 照实说：下面写的功能都已合入并过了自动测试，但还没有在真机上验收过：真手机扫码遥控、往真实 App 里打字、真推送、真的智谱调用、定时任务到点真跑，都没验。你试了有问题，欢迎提 [issue](https://github.com/hllqkb/freefly/issues)。

## 特点

<table>
  <tr>
    <td width="33%" valign="top"><h3>开源</h3>MIT 许可证，代码全在这个仓库里。软件本身不收钱，没有遥测。</td>
    <td width="33%" valign="top"><h3>不用账号</h3>软件本身不用注册登录。用云端模型只需要那一家的 key，用本机模型什么都不用。</td>
    <td width="33%" valign="top"><h3>模型自己选</h3>默认用智谱的免费视觉模型。也能接别家、用 ChatGPT 订阅，或者用 Ollama 跑本机模型。</td>
  </tr>
  <tr>
    <td valign="top"><h3>手机上说，Mac 上做</h3>手机扫码打开网页，用手机输入法的语音说话。不装 App，只走你自己的局域网，不经过任何服务器。</td>
    <td valign="top"><h3>要紧的事先问</h3>发送、删除、付款、输入密码之前默认先弹确认。支付、银行类 App 默认不碰。1 秒内连按两下 Esc 全部停。</td>
    <td valign="top"><h3>中文界面</h3>菜单、设置、权限引导、报错都是简体中文。</td>
  </tr>
</table>

## 三步上手

需要 macOS 14 或更新，Apple 芯片。现在只能从源码装；安装包 **计划中**。

要准备的只有一样：给 Mac 上的规划模型一个 key（智谱的免费）。语音不用 key，在手机上用输入法说。

**1. 装**（要先有命令行工具和 Python 3.11 以上或 [uv](https://docs.astral.sh/uv/)）

```bash
xcode-select --install
git clone https://github.com/hllqkb/freefly && cd freefly
make app
open app/build/Freefly.app
```

**2. 给权限，给规划模型一个 key**

- 在「系统设置 > 隐私与安全性」里给 **Freefly** 打开屏幕录制、辅助功能。给终端没用。开完屏幕录制后选「退出并重新打开」。
- 默认模型是智谱的 `glm-4.6v-flash`（官方标注免费的视觉模型）：
  1. 打开 <https://bigmodel.cn/usercenter/proj-mgmt/apikeys>，注册或登录。
  2. 新建一个 API key，复制。
  3. 回到自由飞的引导页（或「设置 > 模型」），选智谱，粘贴，存储。key 存在登录钥匙串里。
- 不想用智谱也行，见下面的 [模型](#模型)。
- 还没有 key？先点引导页的演示，它不联网，什么都不碰。

**3. 下指令**

| 怎么下 | 要什么 |
|---|---|
| **手机上说**（推荐） | 打开手机遥控，扫码，用手机输入法的语音说（比如豆包输入法）。语音识别是手机输入法做的，自由飞不需要语音 key |
| Mac 上打字 | 点菜单栏图标，输入要做的事 |
| Mac 上按住说 | 按住 Control+空格（和切换输入法冲突时自动改成 Control+Shift+空格）。这条路要 Mac 自己转文字：存一个硅基流动 key，或在「设置 > 语音」下载本机 Whisper 模型，还要给麦克风权限 |

## 截图

<table>
  <tr>
    <td width="40%" rowspan="2" align="center"><img src="docs/assets/shot-popover.png" alt="菜单栏弹窗：输入任务、四种模式、当前任务的每一步、手机遥控开关"><br>菜单栏弹窗</td>
    <td width="60%" align="center"><img src="docs/assets/shot-phone.png" alt="设置里的手机遥控页：开关、三步用法、推送到手机"><br>设置 · 手机遥控</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/assets/shot-models.png" alt="设置里的模型页：选服务商、填模型名、存密钥"><br>设置 · 模型</td>
  </tr>
</table>

<sub>这三张是应用自己离屏渲染出来的界面图，不是使用中的截屏：里面的任务是示例数据，模型页选的是演示模型。</sub>

## 四种模式

| 模式 | 它做什么 |
|---|---|
| 演练 | 只告诉你它会怎么做，什么都不碰 |
| 后台 | 在别的应用里干活，你的鼠标不动 |
| 接管 | 真的动你的鼠标和键盘 |
| 讲解 | 只指给你看、讲给你听，不动手 |

## 手机遥控

1. 在「设置 > 手机遥控」（或菜单栏弹窗）里打开开关，Mac 上出现二维码。
2. 手机连同一个 Wi-Fi，用相机或微信扫码，在浏览器里打开网页。不用装 App。
3. 点输入框，用手机输入法的语音说话，或者直接打字。
4. 进度、回答在网页里看；要确认的动作在手机上点同意或拒绝；随时能停。

网页顶上有两个模式：

| 模式 | 做什么 |
|---|---|
| 交给自由飞 | 你说的话是一个任务，Mac 上的模型看着屏幕去做 |
| 打字到电脑 | 你说的话直接打到 Mac 的光标处，停 0.8 秒自动打过去，还能在手机上改；点「发送（回车）」替你按回车。不经过模型，不用任何 key |

安全上要知道的：

- 只在局域网里直连，不经过任何服务器，不用注册账号。
- 二维码就是钥匙。请求都用二维码里的配对码签名，配对码本身不上网。拿到二维码的人在同一个 Wi-Fi 下能让这台 Mac 执行任务、往最前面的 App 里打字并按回车，所以别截图发给别人；要作废就点「更换配对码」。
- 流量是明文 HTTP，同一个 Wi-Fi 上的人有可能看到文字。只在你信得过的 Wi-Fi 下打开。
- 「打字到电脑」可以在「设置 > 手机遥控」里单独关掉。它不受「只起草不发送」限制。

「打字到电脑」来自 [VoiceBridge-CC](https://github.com/hllqkb/VoiceBridge-CC)（MIT）。

## 推送到手机

可选，默认关。任务完成、中断、卡住或等你确认时提醒你，支持 Bark、飞书群机器人、企业微信群机器人。

- 推送会经过你选的那一家的服务器。不发截图，不发配对码。
- 可以设成只说发生了什么，不带任务内容。
- 电脑睡眠时不会推送。

## 模型

Mac 上需要一个能看图的规划模型。几条路：

| 选择 | 要什么 |
|---|---|
| 智谱 `glm-4.6v-flash`（默认） | 一个智谱 key，官方标注免费 |
| 硅基流动、阿里云百炼、火山方舟 | 各家的 key，有预设；免费额度和要不要实名见 [docs/cn-models.md](docs/cn-models.md) |
| ChatGPT 订阅 | 本机已登录的 Codex CLI，不用 API key。Claude 要用 Anthropic API key：Anthropic 的条款不允许其他 App 走 Claude 订阅 |
| DeepSeek、OpenAI、Anthropic、Gemini、OpenRouter、OpenAI 兼容接口 | 对应的 key |
| 本机模型（Ollama） | 什么都不用，截图不出电脑 |

- **额度用完自动换下一家**：规划模型被限流、额度用完或密钥被拒时，同一轮请求改发给备用模型，并告诉你换了。自动备用只在智谱、火山方舟、阿里云百炼里你存了 key 的几家之间换，不会把屏幕发给你没选过的公司。细节见 [docs/quota.md](docs/quota.md)。
- **本地代理**：访问模型要走本机代理时，在「设置 > 模型 > 本地代理」填端口。国内模型一般不用填。

## 安全护栏

- **确认**：发送、删除、付款、输入密码前默认先问，倒计时内不点同意就放弃。
- **禁碰应用**：名单里的 App 不点、不输入、不打开，窗口在发给模型的截图里涂黑。默认包含支付、银行和密码管理器。
- **只起草不发送**：在名单里的聊天和发帖 App 中，只把内容写进输入框，不按发送，写完告诉你「已写好，等你按发送」。
- **运行回执**：每个任务结束后留一张回执，只存在这台 Mac 上。
- **隐私模式**：只共享一个 App 的窗口，其他区域遮黑。
- **停止**：1 秒内连按两下 Esc，始终有效。

两份名单都在「设置 > 安全与隐私」里改。

## 定时任务

把做成过的一件事存成例行任务，到点自己做一遍。

1. 在隐私模式下共享一个 App，让自由飞做成一件事。
2. 打开「历史记录」，在那次任务下面点「存为例行任务」。
3. 在「设置 > 定时任务」里定时间和星期。
4. 头一回到点只演练：列出步骤，不动鼠标键盘。你看过演练结果，再点「允许正式执行」。

到点能跑的条件：自由飞开着，Mac 没睡眠没锁屏，正处于隐私模式并共享着目标 App。错过的不补跑，会告诉你。没人盯着时，要确认的动作 15 秒内没人同意就当作拒绝。

## 即时指令

向下滚动、向上滚动、下一个标签页、上一个标签页、放大、缩小、再来一次：这几句中文不调模型，直接在本机执行。

## 还没做的（计划中）

- 安装包和一行安装命令。

## 和同类比一比

信息截至 2026-12-17。「未核」是我们没查到确切说法。

|  | 自由飞 Freefly | OpenAI Skydive | 豆包电脑版 | UI-TARS-desktop | Freefall |
|---|---|---|---|---|---|
| 开源 | **是，MIT** | 否 | 否 | 是，Apache-2.0；仓库已归档 | 是，MIT |
| 价格 | 免费 | 要 ChatGPT Pro 或 Business Premium | 有免费版，另有付费专业版 | 软件免费，模型另算 | 软件免费，模型另算 |
| 账号 | **软件本身不用注册** | 要 ChatGPT 账号和订阅 | 要豆包账号（未上手核） | 未核 | 不用 |
| 模型 | **自己选，可以用本机模型**；默认智谱免费模型 | OpenAI 自家 | 豆包自家 | UI-TARS、豆包视觉模型 | 自己选，可以用本机模型 |
| 平台 | macOS 14 以上，Apple 芯片 | macOS 26 以上 | Windows、macOS；Mac 版是否能操作整个桌面未核 | macOS、Windows | macOS；Windows、Linux 预览 |
| 中文界面 | 是 | 未核 | 是 | 未核 | 否 |
| 语音加屏幕 | 是；语音推荐在手机上用输入法说 | 是，实时视频流 | 能看屏幕操作；语音下指令未核 | 未核 | 是 |
| 手机遥控 | 扫码，不装 App，**只走你自己的局域网** | 官方没提 | 有，手机端远程下任务、收进度；是否经云端未核 | 没有；云端远程操作 2025-08-20 已停 | 没有 |
| 发送、删除、付款前确认 | **默认开** | 有，发消息和永久删除前 | 可以暂停和接管；逐步确认未核 | 未核 | 默认开 |

照实说：免费、中文、手机遥控这几样，豆包电脑版也有。Skydive 用的是实时视频流和 OpenAI 自家模型。我们没有和它们做过速度、成功率的对比测试，自由飞好不好用，很大程度取决于你选的模型。

<sub>来源：豆包电脑版看 <a href="https://news.qq.com/rain/a/20260818A07QIB00">腾讯新闻</a>（2026-08-18）、<a href="https://www.163.com/dy/article/L5RA1MNN055284JB.html">新京报</a>（2026-09-02），免费版和付费档来自 <a href="https://post.smzdm.com/p/axkzmdg4/">什么值得买</a>（2026-09-22，二手来源）；Skydive 看 <a href="https://openai.com/index/meet-skydive/">官方公告</a>（2026-12-14）和 <a href="https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac">官方帮助页</a>；UI-TARS-desktop 看 <a href="https://github.com/bytedance/UI-TARS-desktop">仓库</a> 和 <a href="https://github.com/bytedance/UI-TARS-desktop/blob/main/docs/quick-start.md">快速上手</a>；Freefall 看 <a href="https://github.com/walidboulanouar/freefall">仓库</a>。</sub>

## 常见问题

<details>
<summary><b>语音要不要另外的 key？</b></summary>
<br>
在手机上说不用：语音识别是你手机输入法做的，传到 Mac 的已经是文字。只有想在 Mac 上按住快捷键说话，才需要硅基流动的 key 或本机 Whisper 模型。
</details>

<details>
<summary><b>要花钱吗？</b></summary>
<br>
软件本身免费。默认的智谱 <code>glm-4.6v-flash</code> 是智谱官方标注免费的模型，并发和频率限制我们没核到。本机模型（Ollama）不花钱。其他服务商按它们自己的价格算，各家免费额度的情况见 <a href="docs/cn-models.md">docs/cn-models.md</a>。
</details>

<details>
<summary><b>我的屏幕会被发到哪里？</b></summary>
<br>
屏幕截图会发给你选的模型服务商，用来判断下一步点哪里。不想让截图出电脑，就选本机模型。密码框里的内容不读也不传。没有遥测。第一次运行时会写明发什么、发给谁。
</details>

<details>
<summary><b>它乱点怎么办？</b></summary>
<br>
1 秒内连按两下 Esc，所有动作立刻停。发送消息或邮件、删除、付款、输入密码之前，它默认先弹确认，倒计时内不点同意就不执行。这个确认可以在设置里关，建议别关。不放心就先用演练模式，它只说不做。
</details>

<details>
<summary><b>豆包电脑版、Skydive 都能做，为什么还要自由飞？</b></summary>
<br>
它们是成品，装上登录就能用，这一点比自由飞省事。自由飞适合在意这几件事的人：想看代码、想自己改；不想注册账号；想自己决定截图发给哪家模型，或者干脆用本机模型；想让手机遥控只在自己的局域网里走。效果上没做过对比测试，不乱说：自由飞很大程度取决于你选的模型，会出错，有时候点不准。
</details>

<details>
<summary><b>支持 Intel Mac、Windows 吗？</b></summary>
<br>
不支持。需要 macOS 14 或更新，Apple 芯片。
</details>

<details>
<summary><b>为什么代码里到处是 freefall？</b></summary>
<br>
自由飞基于 Freefall 修改。内部 Python 包名保留 <code>freefall</code>，这样上游的修复能继续合进来。
</details>

## 致谢

自由飞基于两个 MIT 开源项目修改而来，谢谢两位原作者：

- [Freefall](https://github.com/walidboulanouar/freefall)（github.com/walidboulanouar/freefall，MIT）：语音加屏幕操作电脑的核心。
- [VoiceBridge](https://github.com/diegoyleowu/VoiceBridge)（github.com/diegoyleowu/VoiceBridge，MIT）：手机扫码说话的部分。「打字到电脑」来自它的修改版 [VoiceBridge-CC](https://github.com/hllqkb/VoiceBridge-CC)。

定时任务、Claude CLI 接入等几项改动来自 Freefall 上还没合并的 pull request，作者名单在 `NOTICE` 里。

两份 MIT 声明都保留着：Freefall 的在 `LICENSE`，VoiceBridge 的在 `docs/licenses/VoiceBridge-LICENSE.txt`，说明见 `NOTICE`。

## 许可证

[MIT](LICENSE)。作者 GitHub：[hllqkb](https://github.com/hllqkb)。
