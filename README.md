# DS AiLimitControl

How much of your weekly and 5-hour Claude and ChatGPT (Codex) subscription limits is left — right in the menu bar. Alerts at 75% and 90%. Free.

[![Latest release](https://img.shields.io/github/v/release/dstudiolabs/ds-ailimitcontrol?label=download&color=C6F43F&labelColor=0E0F12)](https://github.com/dstudiolabs/ds-ailimitcontrol/releases)
[![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-0E0F12)](https://dstudio.com.ua/soft/ds-ailimitcontrol/)
[![License: MIT](https://img.shields.io/badge/license-MIT-0E0F12)](LICENSE)

<p align="center">
  <img src="docs/en-03-panel-normal.png" width="300" alt="DS AiLimitControl — panel normal">
  <img src="docs/en-08-settings-general.png" width="300" alt="DS AiLimitControl — settings general">
  <img src="docs/en-05-panel-nologin.png" width="300" alt="DS AiLimitControl — panel nologin">
</p>

Your menu bar shows how much of your weekly subscription limit is left: “C 79%  G 45%”. Open the panel to see when it resets, what’s left in the 5-hour window, and separately for Opus or Sonnet. And alerts come early, not when it’s too late.

> **Unofficial app.** Not affiliated with Anthropic or OpenAI. Claude and ChatGPT are trademarks of their owners.

## Features

- **What’s left, in the menu bar** — C is Claude, G is ChatGPT: how much of the weekly limit is left. Used instead of left — with one switch.
- **When it resets** — The day and hour the week resets, what’s left in the 5-hour window, and separate Opus or Sonnet limits if your plan has them.
- **Alerts at 75 / 90%** — One notification per threshold per week. No reminders every five minutes.
- **No new sign-in** — Uses the Claude Code and Codex sign-in already on your Mac. No sign-in? Step-by-step instructions and a “Check again” button.
- **Read-only** — Doesn’t refresh tokens and can’t sign you out — it only looks at what’s left.
- **Stays out of the way** — Checks every 5 minutes and when you open the panel. No servers of ours.

17 interface languages (follows the system, switchable in Settings), light and dark theme, built-in update check.
Everything runs on your Mac — no accounts, no servers of ours.

## Install

**Download:** [DS-AiLimitControl.dmg](https://github.com/dstudiolabs/ds-ailimitcontrol/releases/latest/download/DS-AiLimitControl.dmg) (or [DS-AiLimitControl.zip](https://github.com/dstudiolabs/ds-ailimitcontrol/releases/latest/download/DS-AiLimitControl.zip)) from the [latest release](https://github.com/dstudiolabs/ds-ailimitcontrol/releases) or from
[dstudio.com.ua/soft/ds-ailimitcontrol](https://dstudio.com.ua/soft/ds-ailimitcontrol/). Open the .dmg and drag **DS AiLimitControl** to Applications.
The app is signed with a Developer ID and notarized by Apple.

**Homebrew:**

```sh
brew tap dstudiolabs/tap
brew trust dstudiolabs/tap   # Homebrew 5 asks to trust third-party taps once
brew install --cask ds-ailimitcontrol
```

Requires macOS 14.0 or later, Apple Silicon or Intel.

## Build from source

Needs Xcode Command Line Tools (`xcode-select --install`) and Python 3 — no Xcode project, no SwiftPM.

```sh
git clone https://github.com/dstudiolabs/ds-ailimitcontrol.git
cd ds-ailimitcontrol
bin/build.sh ai-limits               # → build/ai-limits/DS AiLimitControl.app
bin/build.sh ai-limits --universal   # arm64 + x86_64
```

Without a signing certificate the app is signed ad-hoc (`SIGN_ID=-`); set `SIGN_ID="Developer ID Application: …"` to use yours.

Layout: `ai-limits/` — the app (`app.conf`, `Sources/`, `i18n/`), `DStudioKit/` — the shared base of DStudio apps
(theme, onboarding, settings, permissions, components, updates), `tools/strings.py` — builds the localizations and stops
the build if a string is missing in any language.

## License

[MIT](LICENSE) © 2026 DStudio. Made in [DStudio](https://dstudio.com.ua) — more free apps: <https://dstudio.com.ua/soft>.

## Українською

**DS AiLimitControl** — Скільки тижневого й п’ятигодинного ліміту підписки Claude і ChatGPT (Codex) лишилось — прямо в рядку меню. Попередження на 75% і 90%. Безкоштовно.

- Завантажити: [DS-AiLimitControl.dmg](https://github.com/dstudiolabs/ds-ailimitcontrol/releases/latest/download/DS-AiLimitControl.dmg) (або [.zip](https://github.com/dstudiolabs/ds-ailimitcontrol/releases/latest/download/DS-AiLimitControl.zip)), macOS 14.0+, Apple Silicon і Intel.
- Через Homebrew: `brew tap dstudiolabs/tap && brew trust dstudiolabs/tap && brew install --cask ds-ailimitcontrol`
- Сторінка програми: <https://dstudio.com.ua/soft/ds-ailimitcontrol/>

Безкоштовно, відкритий код (MIT). Працює на вашому Mac, без наших серверів.
