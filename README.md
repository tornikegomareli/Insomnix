<p align="center">
  <img src="docs/icon.png" width="96" alt="Insomnix icon" />
</p>
<h1 align="center">Insomnix</h1>
<p align="center">Keeps your Mac awake and locked while your agents work.</p>

<p align="center">
  <img src="docs/screenshot.png" width="90%" alt="Pixel agents fight a merge conflict boss in deep space on the Insomnix lock screen" />
</p>

## Why

macOS ties together two things that agent work needs apart. When you step away, the system locks the screen and then sleeps. Sleep stops your agents. The standard fix is `caffeinate`: hold a power assertion and the Mac stays awake. That fixes the work and breaks the privacy, because an awake Mac is also an unlocked Mac. Anyone who walks past can read your screen or use your keyboard.

Insomnix splits the two apart. It holds an IOKit power assertion, the same mechanism `caffeinate -d` uses, so the Mac does not idle-sleep, start the screen saver, or lock itself. Then it puts its own lock on top: a blurred window above every other window that takes the keyboard and the mouse until you authenticate with Touch ID or your password. The login session underneath never changes state. Your agents keep running. They run behind a curtain.

A lock screen has to show something, so this one shows the work. Every agent process on the Mac (`claude`, `codex`, `pi`, `cursor`, `grok`) becomes a pixel character. They fight bugs, bosses, and each other in levels that are generated fresh for each lock, with a different scenery and a different scenario every time. The fight scales with the real CPU load of your agents, so one look from across the room tells you whether they are still working.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/tornikegomareli/Insomnix/main/install.sh | bash
```

Or download [**Insomnix.dmg**](https://github.com/tornikegomareli/Insomnix/releases/latest/download/Insomnix.dmg). Requires macOS 26.

See it move on the [landing page](https://tornikegomareli.github.io/Insomnix/).

## What it is not

The lock is an abstraction drawn over your desktop. It is not the macOS lock screen. A restart ends it, macOS permission prompts can appear above it, and closing the lid still sleeps the Mac unless it is on power with an external display. It keeps eyes and hands off your work at a desk. It does not replace FileVault and the real lock when the machine is out of your sight for long.

## License

MIT. Insomnix is not affiliated with Anthropic, OpenAI, Anysphere, xAI, or the makers of pi.
