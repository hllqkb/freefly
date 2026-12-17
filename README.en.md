<p align="center">
  <img src="docs/assets/hero.svg" alt="Freefly (自由飞): tell your Mac what to do and it clicks and types for you" width="100%">
</p>

<p align="center">
  <b>Tell your Mac what to do and it moves the mouse and keyboard for you.</b><br>
  An open source voice and screen assistant for macOS: no account, any model you choose, Chinese-first UI.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: MIT" src="docs/assets/badge-license.svg"></a>
  <img alt="Platform: macOS 14 or later, Apple silicon" src="docs/assets/badge-platform.svg">
  <img alt="UI: Simplified Chinese" src="docs/assets/badge-ui.svg">
  <img alt="Release: coming soon" src="docs/assets/badge-release-en.svg">
</p>

<p align="center"><a href="README.md">简体中文</a> · English</p>

---

## What it is

Freefly (自由飞) watches your screen, listens to you, and clicks and types for you. Say "search the browser for tomorrow's weather in Shanghai" and it finds the browser, opens it and types the query.

Products like this already exist: OpenAI's Skydive and ByteDance's Doubao desktop app both operate your computer for you, and Doubao also has a phone remote and a free tier. What Freefly does differently:

- **Open source**: MIT, all the code is here, and you can change it.
- **No account**: the app itself has no sign-up or login.
- **Any model you choose**: you pick the provider, or run a local model so screenshots never leave your Mac.
- **Remote stays on your own network**: the phone talks to the Mac directly over your LAN, with no server in between.
- **Sensitive actions are confirmed by default**: it asks before sending, deleting, paying or entering a password.

> In development, no release yet; for now you build from source.
>
> To be straight: everything described below is merged and passes the automated tests, but none of it has been accepted on real devices yet: scanning with a real phone, typing into real apps, real push, real Zhipu calls and real scheduled runs are all unverified. If something breaks for you, please open an [issue](https://github.com/hllqkb/freefly/issues).

## Features

<table>
  <tr>
    <td width="33%" valign="top"><h3>Open source</h3>MIT licensed, all the code is in this repo. The app costs nothing and has no telemetry.</td>
    <td width="33%" valign="top"><h3>No account</h3>No sign-up or login for the app. A hosted model needs only that provider's key; a local model needs nothing.</td>
    <td width="33%" valign="top"><h3>Any model</h3>Defaults to Zhipu's free vision model. Other providers, a ChatGPT subscription, or a local model through Ollama also work.</td>
  </tr>
  <tr>
    <td valign="top"><h3>Speak on the phone</h3>Scan a QR code, open a web page and dictate with your phone keyboard. No app, your own LAN only, no server in between.</td>
    <td valign="top"><h3>Asks first</h3>It asks by default before sending, deleting, paying or entering a password. Payment and banking apps are off limits by default. Esc twice stops everything.</td>
    <td valign="top"><h3>Chinese UI</h3>Menus, settings, permission guide and errors are in Simplified Chinese.</td>
  </tr>
</table>

## Get started in three steps

macOS 14 or later on Apple silicon. For now you build from source; a download is **planned**.

You need one thing: a key for the planner model on the Mac (Zhipu's is free). Voice needs no key: you dictate on your phone.

**1. Install** (needs the Command Line Tools and Python 3.11+ or [uv](https://docs.astral.sh/uv/))

```bash
xcode-select --install
git clone https://github.com/hllqkb/freefly && cd freefly
make app
open app/build/Freefly.app
```

**2. Grant permissions, give the planner a key**

- Under System Settings > Privacy & Security, turn on Screen Recording and Accessibility for **Freefly** itself. Granting them to your terminal does nothing. After Screen Recording, choose Quit & Reopen.
- The default model is Zhipu's `glm-4.6v-flash`, which Zhipu lists as a free vision model:
  1. Open <https://bigmodel.cn/usercenter/proj-mgmt/apikeys> and sign up or log in.
  2. Create an API key and copy it.
  3. Back in Freefly's onboarding (or Settings > 模型), pick 智谱, paste the key and save. It is stored in your login Keychain.
- Prefer something else? See [Models](#models).
- No key yet? Try the demo on the first page. It uses no network and touches nothing.

**3. Give it a task**

| How | What it needs |
|---|---|
| **Speak on the phone** (recommended) | Turn on the phone remote, scan the code, dictate with your phone keyboard (for example the Doubao input method). The phone keyboard does the speech recognition, so Freefly needs no voice key |
| Type on the Mac | Click the menu bar icon and write what you want |
| Hold to talk on the Mac | Hold Control+Space (moved to Control+Shift+Space if that key switches input sources). The Mac then has to transcribe: save a SiliconFlow key or download a local Whisper model under Settings > 语音, and grant Microphone |

## Screenshots

<table>
  <tr>
    <td width="40%" rowspan="2" align="center"><img src="docs/assets/shot-popover.png" alt="Menu bar popover: task field, four modes, the steps of the current task, phone remote switch"><br>Menu bar popover</td>
    <td width="60%" align="center"><img src="docs/assets/shot-phone.png" alt="Settings, phone remote tab: the switch, three steps, push to phone"><br>Settings · Phone remote</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/assets/shot-models.png" alt="Settings, models tab: pick a provider, name the model, save its key"><br>Settings · Models</td>
  </tr>
</table>

<sub>These three are the app's own offscreen renders of its UI, not captures of a live session: the tasks are sample data and the models tab shows the demo model.</sub>

## Four modes

| Mode | What it does |
|---|---|
| Dry-run | Shows what it would do and touches nothing |
| Background | Works inside another app while your pointer stays put |
| Drive | Uses your real mouse and keyboard |
| Guide | Points and explains, never acts |

## Phone remote

1. Turn on the switch under Settings > 手机遥控, or in the menu bar popover. The Mac shows a QR code.
2. With the phone on the same Wi-Fi, scan it with the camera. A web page opens in the phone browser. No app to install.
3. Tap the text field and dictate with your phone keyboard, or just type.
4. Progress and answers show on the page; approve or deny confirmations there; stop at any time.

The page has two modes:

| Mode | What it does |
|---|---|
| 交给自由飞 (hand it to Freefly) | What you say is a task; the model on the Mac watches the screen and does it |
| 打字到电脑 (type on the computer) | What you say is typed at the Mac's caret after a 0.8 s pause, and can still be edited from the phone; 发送（回车） presses Return. No model, no key |

What to know about its security:

- The phone talks to the Mac directly over your LAN. No server in between, no account.
- The QR code is the key. Requests are signed with the pairing key from the QR code, and the key itself is never sent. Anyone who has the QR code and is on the same Wi-Fi can make this Mac run tasks, and type into the frontmost app and press Return, so do not share a screenshot of it; choose 更换配对码 to invalidate it.
- Traffic is plain HTTP, so others on the same Wi-Fi may be able to read the text. Use it only on Wi-Fi you trust.
- The typing mode has its own switch under Settings > 手机遥控. It is not limited by the draft-only list.

The typing mode comes from [VoiceBridge-CC](https://github.com/hllqkb/VoiceBridge-CC) (MIT).

## Push to your phone

Optional, off by default. Get told when a task finishes, is cut short, stalls or waits for your yes, through Bark, a Feishu group bot or a WeCom group bot.

- Pushes go through the service you pick. No screenshots, no pairing key.
- You can limit them to a one-line status with no task content.
- Nothing is pushed while the Mac sleeps.

## Models

The Mac needs a planner model that can read images. Your options:

| Choice | What it needs |
|---|---|
| Zhipu `glm-4.6v-flash` (default) | A Zhipu key; listed by Zhipu as free |
| SiliconFlow, Alibaba Bailian, Volcengine Ark | That provider's key; presets included. Free quotas and identity rules are in [docs/cn-models.md](docs/cn-models.md) (in Chinese) |
| A ChatGPT subscription | The Codex CLI already signed in on this Mac; no API key. Claude needs an Anthropic API key: Anthropic's terms do not let other apps use a Claude plan |
| DeepSeek, OpenAI, Anthropic, Gemini, OpenRouter, any OpenAI-compatible endpoint | The matching key |
| A local model (Ollama) | Nothing; screenshots never leave the Mac |

- **Automatic fallback when a quota runs out**: if the planner is rate limited, out of quota or its key is refused, the same turn goes to a backup model and you are told. The automatic backups are only the ones among Zhipu, Volcengine Ark and Alibaba Bailian that you saved a key for, so your screen is never sent to a company you did not pick. Details in [docs/quota.md](docs/quota.md) (in Chinese).
- **Local proxy**: if reaching the model needs a proxy on this Mac, set its port under Settings > 模型 > 本地代理.

## Guardrails

- **Confirmation**: it asks before sending, deleting, paying or entering a password, and gives up unless you approve before the countdown ends.
- **Blocked apps**: apps on this list are never clicked, typed into or opened, and their windows are blacked out in the screenshots the model sees. Payment, banking and password manager apps are on it by default.
- **Draft only**: in the listed chat and posting apps it writes the text into the input box and does not press send; it tells you the draft is ready.
- **Run receipts**: every task leaves a receipt, kept on this Mac only.
- **Private mode**: share one app's windows; everything else is blacked out.
- **Stop**: Esc twice within one second always works.

Both lists are edited under Settings > 安全与隐私.

## Scheduled routines

Save something Freefly has done once as a routine, and it repeats it on a schedule.

1. In Private mode, share one app and have Freefly complete a task.
2. Open History and choose 存为例行任务 under that task.
3. Set the time and days under Settings > 定时任务.
4. The first scheduled run is a dry run: it lists the steps and touches nothing. After you have looked at the result, choose 允许正式执行.

A routine runs only when Freefly is open, the Mac is awake and unlocked, and Private mode is sharing the target app. Missed runs are not made up; you are told. With nobody watching, an action that needs confirmation is denied after 15 seconds.

## Instant commands

A few phrases run on the Mac without calling a model, in English or Chinese: scroll down (向下滚动), scroll up, next tab, previous tab, zoom in, zoom out, again.

## Not done yet (planned)

- A download and a one-line installer.

## Comparison

As of 2026-12-17. "Not verified" means we found no clear statement.

|  | Freefly | OpenAI Skydive | Doubao desktop (豆包电脑版) | UI-TARS-desktop | Freefall |
|---|---|---|---|---|---|
| Open source | **Yes, MIT** | No | No | Yes, Apache-2.0; repo archived | Yes, MIT |
| Price | Free | Needs ChatGPT Pro or Business Premium | Has a free tier, plus paid plans | App is free, models cost extra | App is free, models cost extra |
| Account | **None for the app itself** | ChatGPT account and subscription | Doubao account (not verified hands-on) | Not verified | None |
| Model | **Your choice, including local models**; defaults to a free Zhipu model | OpenAI's own | Doubao's own | UI-TARS and Doubao vision models | Your choice, including local models |
| Platforms | macOS 14+, Apple silicon | macOS 26+ | Windows, macOS; whether the Mac version controls the whole desktop is not verified | macOS, Windows | macOS; Windows and Linux in preview |
| Chinese UI | Yes | Not verified | Yes | Not verified | No |
| Voice plus screen | Yes; for voice we suggest dictating on the phone | Yes, live video | Sees and operates the screen; voice commands not verified | Not verified | Yes |
| Phone remote | QR code, no app, **stays on your own LAN** | Not mentioned by OpenAI | Yes, start tasks and get progress from the phone; whether it goes through their cloud is not verified | No; its hosted remote operator ended on 2025-08-20 | No |
| Confirm before send, delete, pay | **On by default** | Yes, before sending and permanent deletion | Can pause and take over; step-by-step confirmation not verified | Not verified | On by default |

To be straight about it: Doubao desktop is also free to start, in Chinese, and has a phone remote. Skydive streams live video to OpenAI's own models. We have not benchmarked Freefly against either for speed or success rate, and how well Freefly works depends a lot on the model you pick.

<sub>Sources: Doubao desktop from <a href="https://news.qq.com/rain/a/20260818A07QIB00">Tencent News</a> (2026-08-18) and <a href="https://www.163.com/dy/article/L5RA1MNN055284JB.html">Beijing News</a> (2026-09-02), its free tier and paid plans from a <a href="https://post.smzdm.com/p/axkzmdg4/">user write-up</a> (2026-09-22, secondary); Skydive from OpenAI's <a href="https://openai.com/index/meet-skydive/">announcement</a> (2026-12-14) and <a href="https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac">help page</a>; UI-TARS-desktop from its <a href="https://github.com/bytedance/UI-TARS-desktop">repo</a> and <a href="https://github.com/bytedance/UI-TARS-desktop/blob/main/docs/quick-start.md">quick start</a>; Freefall from its <a href="https://github.com/walidboulanouar/freefall">repo</a>.</sub>

## FAQ

<details>
<summary><b>Does voice need its own key?</b></summary>
<br>
Not when you speak on the phone: your phone keyboard does the speech recognition and the Mac receives text. Only holding the shortcut to talk on the Mac needs a SiliconFlow key or a local Whisper model.
</details>

<details>
<summary><b>Does it cost anything?</b></summary>
<br>
The app is free. The default, Zhipu's <code>glm-4.6v-flash</code>, is listed by Zhipu as a free model; we have not confirmed its rate and concurrency limits. A local model through Ollama costs nothing. Other providers charge their own prices; see <a href="docs/cn-models.md">docs/cn-models.md</a> (in Chinese) for what each one offers for free.
</details>

<details>
<summary><b>Where does my screen go?</b></summary>
<br>
Screenshots go to the model provider you pick, so it can decide where to click next. Choose a local model if nothing should leave your Mac. Password fields are never read or sent. There is no telemetry. The first run states what is sent and to whom.
</details>

<details>
<summary><b>What if it clicks the wrong thing?</b></summary>
<br>
Press Esc twice within one second and everything stops. Before sending a message or email, deleting, paying or entering a password, it asks first by default and does nothing unless you approve before the countdown ends. You can turn this off in Settings; we suggest you keep it on. If you are unsure, start in Dry-run mode, which only describes what it would do.
</details>

<details>
<summary><b>Doubao desktop and Skydive already do this. Why Freefly?</b></summary>
<br>
They are finished products: install, sign in, done. That is easier than Freefly. Freefly is for people who care about these things: reading and changing the code, not signing up for an account, deciding which provider sees their screenshots or using a local model, and keeping the phone remote inside their own LAN. We have not benchmarked it against them, so no claims there: Freefly depends a lot on the model you pick, makes mistakes and sometimes misses the target.
</details>

<details>
<summary><b>Intel Macs or Windows?</b></summary>
<br>
Not supported. It needs macOS 14 or later on Apple silicon.
</details>

<details>
<summary><b>Why does the code say freefall everywhere?</b></summary>
<br>
Freefly is built on Freefall. The internal Python package keeps the name <code>freefall</code> so upstream fixes keep merging.
</details>

## Credits

Freefly is built on two MIT projects. Thanks to both authors:

- [Freefall](https://github.com/walidboulanouar/freefall) (github.com/walidboulanouar/freefall, MIT): the voice and screen core.
- [VoiceBridge](https://github.com/diegoyleowu/VoiceBridge) (github.com/diegoyleowu/VoiceBridge, MIT): dictating from a phone by QR code. The typing mode comes from its modified version, [VoiceBridge-CC](https://github.com/hllqkb/VoiceBridge-CC).

Scheduled routines, the Claude CLI provider and a few other changes come from pull requests that are still open on Freefall; their authors are named in `NOTICE`.

Both MIT notices are kept: Freefall's in `LICENSE`, VoiceBridge's in `docs/licenses/VoiceBridge-LICENSE.txt`, explained in `NOTICE`.

## License

[MIT](LICENSE). Author on GitHub: [hllqkb](https://github.com/hllqkb).
