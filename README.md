<p align="center">
  <img src="docs/assets/hero.svg" alt="自由飞 Freefly：对 Mac 说一句话，它替你点击和打字" width="100%">
</p>

<p align="center">
  <b>对 Mac 说一句话，它自己动鼠标键盘把事办了。</b><br>
  免费、开源、中文界面的 macOS 语音加屏幕助手。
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

思路和 OpenAI 的 Skydive 一样。区别是它免费开源，界面是简体中文，默认走国产模型，还能用手机扫码遥控。

> 还在开发中，没有发布版本。标了 **计划中** 的功能还没合入，其余的现在就有。

## 特点

<table>
  <tr>
    <td width="33%" valign="top"><h3>免费开源</h3>MIT 许可证，代码全在这个仓库里。软件本身不收钱，没有遥测。</td>
    <td width="33%" valign="top"><h3>中文界面</h3>菜单、设置、权限引导、报错都是简体中文。</td>
    <td width="33%" valign="top"><h3>国产免费模型</h3>默认用国产免费模型，引导里带申请 key 的步骤。<b>计划中</b></td>
  </tr>
  <tr>
    <td valign="top"><h3>手机扫码遥控</h3>手机扫二维码，在浏览器里打开网页就能用，不用装 App。<b>计划中</b></td>
    <td valign="top"><h3>随时能停</h3>1 秒内连按两下 Esc，所有动作立刻停。</td>
    <td valign="top"><h3>要紧的事先问</h3>发送、删除、付款、输入密码之前，默认先弹确认。</td>
  </tr>
</table>

## 三步上手

需要 macOS 14 或更新，Apple 芯片。现在只能从源码装；安装包 **计划中**。

**1. 装**（要先有命令行工具和 Python 3.11 以上或 [uv](https://docs.astral.sh/uv/)）

```bash
xcode-select --install
git clone https://github.com/hllqkb/freefly && cd freefly
make app
open app/build/Freefly.app
```

**2. 给权限，选模型**

- 在「系统设置 > 隐私与安全性」里给 **Freefly** 打开屏幕录制、辅助功能、麦克风。给终端没用。开完屏幕录制后选「退出并重新打开」。
- 选一个模型，填 key。key 存在你的登录钥匙串里。现在能用 DeepSeek、OpenAI、Anthropic、Gemini、OpenRouter、任何 OpenAI 兼容接口，或者用 Ollama 跑本机模型。国产免费模型的入口 **计划中**。
- 还没有 key？先点引导页的演示，它不联网，什么都不碰。

**3. 说话**

按住 Control+空格 说话。如果这个键在你的 Mac 上是切换输入法，自由飞会自动改成 Control+Shift+空格。也可以点菜单栏图标打字。

## 截图

<table>
  <tr>
    <td width="33%"><img src="docs/assets/shot-talk.svg" alt="截图待补：说一句话，它去点"></td>
    <td width="33%"><img src="docs/assets/shot-confirm.svg" alt="截图待补：要紧的动作先确认"></td>
    <td width="33%"><img src="docs/assets/shot-phone.svg" alt="截图待补：手机扫码遥控（计划中）"></td>
  </tr>
  <tr>
    <td align="center">说一句话，它去点</td>
    <td align="center">要紧的动作先确认</td>
    <td align="center">手机扫码遥控（计划中）</td>
  </tr>
</table>

## 四种模式

| 模式 | 它做什么 |
|---|---|
| 演练 | 只告诉你它会怎么做，什么都不碰 |
| 后台 | 在别的应用里干活，你的鼠标不动 |
| 接管 | 真的动你的鼠标和键盘 |
| 讲解 | 只指给你看、讲给你听，不动手 |

## 手机遥控（计划中）

做法已经定了，代码还没合入：

1. 手机和 Mac 连同一个 Wi-Fi。
2. 在自由飞里打开手机遥控，屏幕上出现二维码。
3. 手机扫码，在浏览器里打开一个网页。不用装 App。
4. 用手机输入法自带的语音说话，内容传到 Mac。

只走局域网，没有云端，不用注册账号，靠二维码里的随机配对码认设备。流量是明文 HTTP，所以只在你信得过的 Wi-Fi 上用。

## 和同类比一比

信息截至 2026-12-17。「未核」是我们没查到确切说法，「计划中」是还没做完。

| | 自由飞 Freefly | OpenAI Skydive | UI-TARS-desktop | Freefall |
|---|---|---|---|---|
| 价格 | **免费** | 要 ChatGPT Pro 或 Business Premium | 软件免费，模型另算 | 软件免费，模型另算 |
| 开源 | **是，MIT** | 否 | 是，Apache-2.0；仓库已归档 | 是，MIT |
| 平台 | macOS 14 以上，Apple 芯片 | macOS 26 以上 | macOS、Windows | macOS；Windows、Linux 预览 |
| 中文界面 | **是** | 未核 | 未核 | 否 |
| 默认模型 | 国产免费模型（计划中） | OpenAI 自家 | UI-TARS、豆包视觉模型 | 自选，默认海外模型 |
| 语音加屏幕 | 是 | 是，实时视频流 | 未核 | 是 |
| 手机遥控 | 扫码，不装 App（计划中） | 官方没提 | 没有；云端远程操作 2025-08-20 已停 | 没有 |
| 发送、删除、付款前确认 | 默认开 | 有，发消息和永久删除前 | 未核 | 默认开 |

照实说：Skydive 用的是实时视频流和 OpenAI 自家模型，我们没有和它做过速度、成功率的对比测试。自由飞好不好用，很大程度取决于你选的模型。

<sub>来源：Skydive 看 <a href="https://openai.com/index/meet-skydive/">官方公告</a>（2026-12-14）和 <a href="https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac">官方帮助页</a>；UI-TARS-desktop 看 <a href="https://github.com/bytedance/UI-TARS-desktop">仓库</a> 和 <a href="https://github.com/bytedance/UI-TARS-desktop/blob/main/docs/quick-start.md">快速上手</a>；Freefall 看 <a href="https://github.com/walidboulanouar/freefall">仓库</a>。</sub>

## 常见问题

<details>
<summary><b>要花钱吗？</b></summary>
<br>
软件本身免费。模型的费用看你选哪家：本机模型（Ollama）不花钱，其他服务商按它们自己的价格算。默认带一个国产免费模型的入口还在做，<b>计划中</b>。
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
<summary><b>和 Skydive 比效果怎么样？</b></summary>
<br>
没测过，不乱说。Skydive 用实时视频流和 OpenAI 自家模型；自由飞的效果很大程度取决于你选的模型，会出错，有时候点不准。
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
- [VoiceBridge](https://github.com/diegoyleowu/VoiceBridge)（github.com/diegoyleowu/VoiceBridge，MIT）：手机扫码说话的部分。

两份 MIT 声明都保留在 `LICENSE` 和 `NOTICE` 里。

## 许可证

[MIT](LICENSE)。作者 GitHub：[hllqkb](https://github.com/hllqkb)。
