<p align="center">
  <img src="docs/assets/hero.svg" alt="Freefly (自由飞): tell your Mac what to do and it clicks and types for you" width="100%">
</p>

<p align="center">
  <b>Tell your Mac what to do and it moves the mouse and keyboard for you.</b><br>
  A free, open source voice and screen assistant for macOS, Chinese-first.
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

The idea is the same as OpenAI's Skydive. The differences: it is free and open source, the interface is Simplified Chinese, it defaults to Chinese model providers, and you can drive it from a phone by scanning a QR code.

> In development, no release yet. Anything marked **planned** has not landed; everything else exists today.

## Features

<table>
  <tr>
    <td width="33%" valign="top"><h3>Free and open</h3>MIT licensed, all the code is in this repo. The app costs nothing and has no telemetry.</td>
    <td width="33%" valign="top"><h3>Chinese UI</h3>Menus, settings, permission guide and errors are in Simplified Chinese.</td>
    <td width="33%" valign="top"><h3>Free Chinese model</h3>A free Chinese model by default, with steps to get its key. <b>Planned</b></td>
  </tr>
  <tr>
    <td valign="top"><h3>Phone remote</h3>Scan a QR code and use a web page in the phone browser. No app to install. <b>Planned</b></td>
    <td valign="top"><h3>Stops at once</h3>Press Esc twice within one second and everything stops.</td>
    <td valign="top"><h3>Asks first</h3>Before sending, deleting, paying or entering a password, it asks by default.</td>
  </tr>
</table>

## Get started in three steps

macOS 14 or later on Apple silicon. For now you build from source; a download is **planned**.

**1. Install** (needs the Command Line Tools and Python 3.11+ or [uv](https://docs.astral.sh/uv/))

```bash
xcode-select --install
git clone https://github.com/hllqkb/freefly && cd freefly
make app
open app/build/Freefly.app
```

**2. Grant permissions, pick a model**

- Under System Settings > Privacy & Security, turn on Screen Recording, Accessibility and Microphone for **Freefly** itself. Granting them to your terminal does nothing. After Screen Recording, choose Quit & Reopen.
- Pick a model and paste its key. Keys are stored in your login Keychain. Working today: DeepSeek, OpenAI, Anthropic, Gemini, OpenRouter, any OpenAI-compatible endpoint, or a local model through Ollama. The free Chinese model option is **planned**.
- No key yet? Try the demo on the first page. It uses no network and touches nothing.

**3. Talk**

Hold Control+Space and speak. If that key switches input sources on your Mac, Freefly moves it to Control+Shift+Space. You can also click the menu bar icon and type.

## Screenshots

<table>
  <tr>
    <td width="33%"><img src="docs/assets/shot-talk.svg" alt="Screenshot to be added: talk, it clicks"></td>
    <td width="33%"><img src="docs/assets/shot-confirm.svg" alt="Screenshot to be added: it asks before it sends"></td>
    <td width="33%"><img src="docs/assets/shot-phone.svg" alt="Screenshot to be added: phone remote (planned)"></td>
  </tr>
  <tr>
    <td align="center">Talk, it clicks</td>
    <td align="center">It asks before it sends</td>
    <td align="center">Phone remote (planned)</td>
  </tr>
</table>

## Four modes

| Mode | What it does |
|---|---|
| Dry-run | Shows what it would do and touches nothing |
| Background | Works inside another app while your pointer stays put |
| Drive | Uses your real mouse and keyboard |
| Guide | Points and explains, never acts |

## Phone remote (planned)

The design is settled; the code has not landed:

1. Put the phone and the Mac on the same Wi-Fi.
2. Turn on the phone remote in Freefly. A QR code appears.
3. Scan it. A web page opens in the phone browser. No app to install.
4. Speak with your phone keyboard's voice input. The text goes to your Mac.

It stays on your local network: no cloud, no account, and a random pairing code from the QR code identifies your phone. Traffic is plain HTTP, so use it only on Wi-Fi you trust.

## Comparison

As of 2026-12-17. "Not verified" means we found no clear statement; "planned" means not finished.

| | Freefly | OpenAI Skydive | UI-TARS-desktop | Freefall |
|---|---|---|---|---|
| Price | **Free** | Needs ChatGPT Pro or Business Premium | App is free, models cost extra | App is free, models cost extra |
| Open source | **Yes, MIT** | No | Yes, Apache-2.0; repo archived | Yes, MIT |
| Platforms | macOS 14+, Apple silicon | macOS 26+ | macOS, Windows | macOS; Windows and Linux in preview |
| Chinese UI | **Yes** | Not verified | Not verified | No |
| Default model | Free Chinese model (planned) | OpenAI's own | UI-TARS and Doubao vision models | Your choice; defaults are non-Chinese providers |
| Voice plus screen | Yes | Yes, live video | Not verified | Yes |
| Phone remote | QR code, no app (planned) | Not mentioned by OpenAI | No; its hosted remote operator ended on 2025-08-20 | No |
| Confirm before send, delete, pay | On by default | Yes, before sending and permanent deletion | Not verified | On by default |

To be straight about it: Skydive streams live video to OpenAI's own models, and we have not benchmarked Freefly against it for speed or success rate. How well Freefly works depends a lot on the model you pick.

<sub>Sources: Skydive from OpenAI's <a href="https://openai.com/index/meet-skydive/">announcement</a> (2026-12-14) and <a href="https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac">help page</a>; UI-TARS-desktop from its <a href="https://github.com/bytedance/UI-TARS-desktop">repo</a> and <a href="https://github.com/bytedance/UI-TARS-desktop/blob/main/docs/quick-start.md">quick start</a>; Freefall from its <a href="https://github.com/walidboulanouar/freefall">repo</a>.</sub>

## FAQ

<details>
<summary><b>Does it cost anything?</b></summary>
<br>
The app is free. Model cost depends on the provider you pick: a local model through Ollama costs nothing, other providers charge their own prices. A built-in free Chinese model option is <b>planned</b>.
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
<summary><b>How does it compare with Skydive in practice?</b></summary>
<br>
We have not measured it, so we will not claim anything. Skydive streams live video to OpenAI's own models. Freefly depends a lot on the model you pick; it makes mistakes and sometimes misses the target.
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
- [VoiceBridge](https://github.com/diegoyleowu/VoiceBridge) (github.com/diegoyleowu/VoiceBridge, MIT): dictating from a phone by QR code.

Both MIT notices are kept in `LICENSE` and `NOTICE`.

## License

[MIT](LICENSE). Author on GitHub: [hllqkb](https://github.com/hllqkb).
