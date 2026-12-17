<h1 align="center">Freefly 自由飞</h1>

<p align="center"><b>对 Mac 说一句话，它自己动鼠标键盘把事办了。免费、开源、中文界面。</b></p>

<p align="center">简体中文 · <a href="README.en.md">English</a></p>

<p align="center">
  <img src="docs/site/assets/demo.gif" alt="演示 GIF 占位（待录制）：说一句话，小助手飞到目标位置点击" width="560">
</p>

Freefly 自由飞是 macOS 上的语音加屏幕助手：它看着你的屏幕，听你说话，替你点击和打字。思路和 OpenAI 的 Skydive 一样，区别是它免费开源、界面是简体中文、默认走国产模型，还能用手机扫码遥控。

> 状态：开发中，还没有发布版本。下面标了 **计划中** 的功能还没合入，其余的现在就有。

## 它能做什么

- 说一句「在浏览器里搜一下 xxx」，它看屏幕、找位置、点击、输入。
- 四种模式：演练（只告诉你它会怎么做，什么都不碰）、后台（在别的应用里干活，你的鼠标不动）、接管（真的动鼠标键盘）、讲解（只指给你看，不动手）。
- 默认用国产免费模型：**计划中**。
- 手机扫码遥控：**计划中**。

## 安装

需要 macOS 14 或更新，Apple 芯片。Intel Mac 不支持。

现在只能从源码装（要先装命令行工具 `xcode-select --install`，以及 Python 3.11 以上或 [uv](https://docs.astral.sh/uv/)）：

```bash
git clone https://github.com/hllqkb/freefly && cd freefly
make app
open app/build/Freefly.app
```

安装包和一行安装命令：**计划中**，发布时补在这里。

## 第一次打开

1. 先点引导页的演示。它不需要 key，不联网，什么都不碰。
2. 给三个权限：屏幕录制、辅助功能、麦克风。在「系统设置 > 隐私与安全性」里打开 **Freefly** 这一项，给终端没用。开完屏幕录制后选「退出并重新打开」。
3. 选模型，填 key。key 存在你的登录钥匙串里。
   - 国产免费模型的入口和申请 key 的步骤：**计划中**。
   - 现在能用的：DeepSeek、OpenAI、Anthropic、Gemini、OpenRouter，任何 OpenAI 兼容接口，或者用 Ollama 跑本机模型。
4. 按住说话快捷键说话。默认是 Control+空格；如果它在你的 Mac 上是切换输入法的键，Freefly 会自动改成 Control+Shift+空格。也可以点菜单栏图标打字。

## 手机遥控

**计划中**，做法已经定了：

1. 手机和 Mac 连同一个 Wi-Fi。
2. 在 Freefly 里打开手机遥控，屏幕上出现二维码。
3. 手机扫码，在浏览器里打开一个网页。不用装 App。
4. 用手机输入法自带的语音说话，内容传到 Mac。

只走局域网，没有云端，不用注册账号，靠二维码里的随机配对码认设备。流量是明文 HTTP，所以只在你信得过的 Wi-Fi 上用。

## 安全

- **连按两下 Esc**（1 秒内），所有动作立刻停。
- 发送消息或邮件、删除、付款、输入密码之前，默认先弹确认，倒计时内不点同意就不执行。可以在设置里关，建议别关。
- 密码框里的内容不读也不传。
- 没有遥测。
- 屏幕截图会发给你选的模型服务商。不想让截图出电脑，就选本机模型。第一次运行时会写明发什么、发给谁。

## 和同类比一比

信息截至 2026-12-17。「未核」是我们没查到确切说法，「计划中」是还没做完。

| | Freefly 自由飞 | OpenAI Skydive | UI-TARS-desktop | Freefall |
|---|---|---|---|---|
| 价格 | 免费 | 要 ChatGPT Pro 或 Business Premium | 软件免费，模型另算 | 软件免费，模型另算 |
| 开源 | 是，MIT | 否 | 是，Apache-2.0；仓库已归档 | 是，MIT |
| 平台 | macOS 14 以上，Apple 芯片 | macOS 26 以上 | macOS、Windows | macOS；Windows、Linux 预览 |
| 中文界面 | 是 | 未核 | 未核 | 否 |
| 默认模型 | 国产免费模型（计划中） | OpenAI 自家 | UI-TARS、豆包视觉模型 | 自选，默认海外模型 |
| 语音加屏幕 | 是 | 是，实时视频流 | 未核 | 是 |
| 手机遥控 | 扫码，不装 App（计划中） | 官方没提 | 没有；云端远程操作 2025-08-20 已停 | 没有 |
| 发送、删除、付款前确认 | 默认开 | 有，发消息和永久删除前 | 未核 | 默认开 |

照实说：Skydive 用的是实时视频流和 OpenAI 自家模型，我们没有和它做过速度、成功率的对比测试。Freefly 好不好用，很大程度取决于你选的模型。

来源：Skydive 看 [官方公告](https://openai.com/index/meet-skydive/)（2026-12-14）和 [官方帮助页](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac)；UI-TARS-desktop 看 [仓库](https://github.com/bytedance/UI-TARS-desktop) 和 [快速上手](https://github.com/bytedance/UI-TARS-desktop/blob/main/docs/quick-start.md)；Freefall 看 [仓库](https://github.com/walidboulanouar/freefall)。

## 致谢

Freefly 基于两个 MIT 开源项目修改而来：

- [Freefall](https://github.com/walidboulanouar/freefall)（MIT）：语音加屏幕操作电脑的核心。
- [VoiceBridge](https://github.com/diegoyleowu/VoiceBridge)（MIT）：手机扫码说话的部分。

谢谢两位原作者。两份 MIT 声明都保留在 `LICENSE` 和 `NOTICE` 里。为了能继续合入上游的修复，内部 Python 包名仍然叫 `freefall`。

## 许可证

MIT。作者 GitHub：[hllqkb](https://github.com/hllqkb)。
