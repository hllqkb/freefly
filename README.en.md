<h1 align="center">Freefly (自由飞)</h1>

<p align="center"><b>Tell your Mac what to do and it moves the mouse and keyboard for you. Free, open source, Chinese-first.</b></p>

<p align="center"><a href="README.md">简体中文</a> · English</p>

<p align="center">
  <img src="docs/site/assets/demo.gif" alt="Demo GIF placeholder (to be recorded): say one sentence and the companion flies to the target and clicks" width="560">
</p>

Freefly is a voice and screen assistant for macOS. It watches your screen, listens to you, and clicks and types for you. The idea is the same as OpenAI's Skydive. The differences: it is free and open source, the interface is Simplified Chinese, it defaults to Chinese model providers, and you can drive it from a phone by scanning a QR code.

> Status: in development, no release yet. Anything marked **planned** has not landed; everything else exists today.

## What it does

- Say "search for xxx in the browser". It reads the screen, finds the spot, clicks and types.
- Four modes: Dry-run (shows what it would do, touches nothing), Background (works inside another app while your pointer stays put), Drive (uses the real mouse and keyboard), Guide (points and explains, never acts).
- A free Chinese model as the default: **planned**.
- Phone remote by QR code: **planned**.

## Install

macOS 14 or later on Apple silicon. Intel Macs are not supported.

For now, build from source (needs the Command Line Tools, `xcode-select --install`, and Python 3.11+ or [uv](https://docs.astral.sh/uv/)):

```bash
git clone https://github.com/hllqkb/freefly && cd freefly
make app
open app/build/Freefly.app
```

A download and a one-line installer: **planned**, to be added here at release.

## First run

1. Try the demo on the first page. It needs no key and no network, and touches nothing.
2. Grant three permissions: Screen Recording, Accessibility, Microphone. Turn on **Freefly** itself under System Settings > Privacy & Security; granting them to your terminal does nothing. After Screen Recording, choose Quit & Reopen.
3. Pick a model and paste its key. Keys are stored in your login Keychain.
   - The free Chinese model option, with steps to get its key: **planned**.
   - Working today: DeepSeek, OpenAI, Anthropic, Gemini, OpenRouter, any OpenAI-compatible endpoint, or a local model through Ollama.
4. Hold the talk shortcut and speak. The default is Control+Space. If that key switches input sources on your Mac, Freefly moves it to Control+Shift+Space. You can also click the menu bar icon and type.

## Phone remote

**Planned.** The design is settled:

1. Put the phone and the Mac on the same Wi-Fi.
2. Turn on the phone remote in Freefly. A QR code appears.
3. Scan it. A web page opens in the phone browser. No app to install.
4. Speak with your phone keyboard's voice input. The text goes to your Mac.

It stays on your local network: no cloud, no account, and a random pairing code from the QR code identifies your phone. Traffic is plain HTTP, so use it only on Wi-Fi you trust.

## Safety

- **Press Esc twice** within one second and everything stops.
- Before sending a message or email, deleting, paying or entering a password, it asks first by default, and does nothing unless you approve before the countdown ends. You can turn this off in Settings; we suggest you keep it on.
- Password fields are never read or sent.
- No telemetry.
- Screenshots go to the model provider you pick. Choose a local model if nothing should leave your Mac. The first run states what is sent and to whom.

## Comparison

As of 2026-12-17. "Not verified" means we found no clear statement; "planned" means not finished.

| | Freefly | OpenAI Skydive | UI-TARS-desktop | Freefall |
|---|---|---|---|---|
| Price | Free | Needs ChatGPT Pro or Business Premium | App is free, models cost extra | App is free, models cost extra |
| Open source | Yes, MIT | No | Yes, Apache-2.0; repo archived | Yes, MIT |
| Platforms | macOS 14+, Apple silicon | macOS 26+ | macOS, Windows | macOS; Windows and Linux in preview |
| Chinese UI | Yes | Not verified | Not verified | No |
| Default model | Free Chinese model (planned) | OpenAI's own | UI-TARS and Doubao vision models | Your choice; defaults are non-Chinese providers |
| Voice plus screen | Yes | Yes, live video | Not verified | Yes |
| Phone remote | QR code, no app (planned) | Not mentioned by OpenAI | No; its hosted remote operator ended on 2025-08-20 | No |
| Confirm before send, delete, pay | On by default | Yes, before sending and permanent deletion | Not verified | On by default |

To be straight about it: Skydive streams live video to OpenAI's own models, and we have not benchmarked Freefly against it for speed or success rate. How well Freefly works depends a lot on the model you pick.

Sources: Skydive from OpenAI's [announcement](https://openai.com/index/meet-skydive/) (2026-12-14) and [help page](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac); UI-TARS-desktop from its [repo](https://github.com/bytedance/UI-TARS-desktop) and [quick start](https://github.com/bytedance/UI-TARS-desktop/blob/main/docs/quick-start.md); Freefall from its [repo](https://github.com/walidboulanouar/freefall).

## Credits

Freefly is built on two MIT projects:

- [Freefall](https://github.com/walidboulanouar/freefall) (MIT): the voice and screen core.
- [VoiceBridge](https://github.com/diegoyleowu/VoiceBridge) (MIT): dictating from a phone by QR code.

Thanks to both authors. Both MIT notices are kept in `LICENSE` and `NOTICE`. The internal Python package is still named `freefall` so upstream fixes keep merging.

## License

MIT. Author on GitHub: [hllqkb](https://github.com/hllqkb).
