<div align="center">

<h1>Death Road to Canada · Trainer</h1>

<p><b>A PowerShell + <code>deathforth</code> trainer for the single-player Steam release.</b><br>
No process injection · No memory editing · Effects last only for the current session</p>

<p>
  <a href="CHANGELOG.md"><img src="https://img.shields.io/badge/version-0.1.3-brightgreen?style=flat-square" alt="Version"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="License"></a>
  <img src="https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-lightgrey?style=flat-square" alt="Platform">
  <img src="https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?style=flat-square&amp;logo=powershell&amp;logoColor=white" alt="PowerShell">
  <img src="https://img.shields.io/badge/game-Death%20Road%20to%20Canada-c0392b?style=flat-square" alt="Game">
</p>

<p><b>English</b> · <a href="README.zh-CN.md">简体中文</a></p>

</div>

---

## Overview

A trainer for the single-player game **Death Road to Canada** (Steam release).
It is built entirely from PowerShell scripts plus the game's built-in `deathforth` script engine: **no process injection, no memory editing, no run-save modification**.

- The panel UI is compiled and run in memory.
- Every effect exists only in the current game session and is fully reverted when you quit.
- The only deliberate exception is **Zombo Points**: they live in the global stats file, so that one panel button writes `gstats.save` (backed up automatically on install).
- Delete `deathforth\hack\hack.df` to return to vanilla.

> **Table of contents**
> [Screenshots](#screenshots) · [Supported game version](#supported-game-version) · [Features and hotkeys](#features-and-hotkeys) · [Panel buttons](#panel-buttons) · [Installation](#installation) · [Usage](#usage) · [Uninstallation](#uninstallation) · [Script warnings](#script-warnings) · [Repository layout](#repository-layout) · [Disclaimer](#disclaimer) · [License](#license)

---

## Screenshots

<div align="center">
  <img src="docs/main-menu.png" alt="Death Road to Canada main menu" width="640">
  <br>
  <em>The game's main menu.</em>
</div>

<br>
<br>

<div align="center">
  <img src="docs/panel.png" alt="DR2C Trainer panel" width="420">
  <br>
  <em>One-click actions, three auto-maintained options, the item picker and a live log.</em>
</div>

---

## Supported game version

| Item | Value |
| --- | --- |
| Game | **Death Road to Canada** (Steam release) |
| Tested version | **JUN-20-2024.10.25** |
| OS | Windows 10 / 11 |
| Dependency | The game's own `deathforth` folder and `boot.df` |

Other game versions may work, but could break if the `deathforth` script API changes.

---

## Features and hotkeys

Hotkeys are kept to a minimum so that `Ctrl+4`~`Ctrl+9` stay free for future features.

| Hotkey | What it does |
| :---: | --- |
| `Ctrl+0` | **Everything at once**: resources, heal, weapons never break, no stamina + clear fatigue, one-hit kill, morale, car durability. *Zombo Points are not included.* |
| `Ctrl+1` | **Infinite resources**: food / gas / medical up to 500, bullets / shotgun shells / rifle shells up to 300 |
| `Ctrl+2` | **Full heal** for the whole team |
| `Ctrl+3` | **Car durability**: chassis and engine locked at max together (immune to crashes, roadblocks and driving wear) |

- `Ctrl+4`~`Ctrl+9` are not bound by this tool; `Ctrl+9` remains the game's built-in debug console.
- Hotkeys are delivered straight to the game window as window messages — no need to open or close the in-game console.
- Ticked options in the panel are re-applied automatically; `Ctrl+0` enables every effect except Zombo Points.

---

## Panel buttons

Functions without a hotkey live on the panel as one-click buttons.

| Panel button | Effect |
| --- | --- |
| **Spawn item…** | Opens the full list of 250 weapons / items with search. Select one, then click **Spawn on character** (double-click or Enter also works) |
| Weapons never break | Current weapons of the whole team never wear out (click again after switching weapons) |
| No stamina + clear fatigue | Swinging weapons costs no stamina, and clears the **TIRED** status of the whole team |
| One-hit kill | Current weapons of the whole team one-shot enemies |
| Max team morale | Raises every member's morale to the cap |
| Car durability | Chassis and engine locked at max together (checkbox) |
| Chassis / Engine | Two inline toggles next to **Car durability** for using one guard on its own; the checkbox follows their state |
| Zombo Points +999 | One-shot grant of 999 points (writes `gstats.save`) |
| Everything on | Same as `Ctrl+0` (Zombo Points excluded) |
| Stop all | Unchecks the auto-maintained options and turns the car guards off |

### Item spawner

- The list contains all 250 weapon definitions (numeric id, Chinese name, English tag); search matches any of them.
- **Inside a mission** the item is dropped at the controlled character's feet and follows the normal pickup rules.
- **On the road or in camp** there is no ground item, so it goes into the first empty weapon slot of the team leader; when all three slots are full, slot C is replaced.
- Before a run has started nothing is spawned and the game shows `START A RUN FIRST`. Id 0 (bare hands) has no object and is ignored.

> Panel buttons are executed through the game's own console, which briefly appears on click. This is how they work without occupying `Ctrl+4`~`Ctrl+9`.

---

## Scrolling text log (for external tools)

The road-driving screen writes its bottom-left scrolling text to a plain text file so external tools can read every line:

- Path: `%APPDATA%\.madgarden\DR2C\dr2c-blurb.log` (the same folder as `gstats.save`).
- Samples are taken on the callbacks this build actually delivers: road start, the road periodic event (roughly every 2-8 seconds, paced by the game), driving resume (console closed / screen restored), road end and the city event card. Each sample reads `blurbtext@` and appends the line only when it changed; nothing is written while the text stays the same.
- Note: this build never dispatches `main-event-road-tick` while driving and gives Deathforth code no per-frame callback (verified with heartbeat probes), so a line that appears and is replaced between two samples can be missed. The newest line usually stays on screen, so the next sample picks it up.
- Format: the first line is a `#` header; after that, one ASCII line per new blurb, LF line endings, oldest first. Bytes outside printable ASCII (the game's colour codes) are written as `?`.
- The file is capped: after it passes 60000 bytes it is trimmed back to the last 30000 bytes.
- It is a separate new file — no save file is created, modified or overwritten. Only driving-screen lines are captured; event-card text is not.

---

## Installation

1. Close the game first.
2. Double-click `install.bat` (if the game is under `Program Files`, you may need to right-click → **Run as administrator**).
3. Seeing `Installed:` means success; saves are backed up to `backup\` automatically.
4. Restart the game once for it to take effect.

---

## Usage

1. Launch the game through Steam and reach the main menu.
2. Double-click `start-panel.bat` (or `启动面板.bat`).
3. When the panel reports a connected DR2C window, tick the features you want.
4. You can also skip the panel and press `Ctrl+0`~`Ctrl+3` in-game.

> If double-clicking a `.bat` does nothing, right-click it and choose **Run as administrator**.

---

## Uninstallation

1. Close the game first.
2. Double-click `uninstall.bat`. It removes only `deathforth\hack\hack.df`, returning the game to vanilla immediately. (The folder is removed as well if it becomes empty; other mod files inside it are left untouched.)
3. This tool never modifies the run save files; the only exception is the Zombo Points button, which writes the global stats file. To restore the pre-install state, copy `gstats.save` back from `backup\`.

---

## Script warnings

- `.ps1` / `.bat` files downloaded from the internet carry the Mark-of-the-Web, so PowerShell / SmartScreen may warn that "this script is not trusted" and block execution. This is not a virus: right-click the file → Properties → tick **Unblock**, or run `unblock.bat` (`解除锁定.bat`) to unblock everything at once.
- The scripts use `-ExecutionPolicy Bypass` only to temporarily bypass the local execution policy for this tool; they do not change the system-wide policy.

---

## Repository layout

```
dr2c-trainer/
├─ install.bat                 install (copies hack.df into the game folder and backs up saves)
├─ uninstall.bat               uninstall (removes only hack.df)
├─ start-panel.bat             launch the panel (English alias)
├─ 启动面板.bat                 launch the panel (original Chinese name, same content)
├─ unblock.bat                 remove the Mark-of-the-Web (English alias)
├─ 解除锁定.bat                 remove the Mark-of-the-Web (original Chinese name, same content)
├─ hack/
│  └─ hack.df                  in-game script, copied to deathforth\hack\ on install
├─ tools/
│  ├─ install.ps1              install logic
│  ├─ uninstall.ps1            uninstall logic
│  ├─ panel.ps1                WinForms panel (embedded C#, compiled in memory)
│  └─ unblock.ps1              batch unblock
├─ docs/
│  ├─ main-menu.png            game main menu screenshot
│  └─ panel.png                panel screenshot used by the README
├─ backup/                     save backups created on install (ignored by .gitignore)
├─ README.md                   English documentation (GitHub front page)
├─ README.zh-CN.md             Chinese documentation
├─ CHANGELOG.md                changelog
└─ LICENSE
```

---

## Disclaimer

- This tool is for **single-player / offline** use only. Do not use it in multiplayer, leaderboards, or any other online scenario.
- Please support the official game. You are responsible for any consequences such as save corruption, disabled achievements, crashes, or anything else caused by using this tool.
- This project is not affiliated with the game's developer, publisher, or Valve / Steam.
- This tool collects and uploads no data, and does not modify run save files. The Zombo Points grant is the only function that writes to disk (`gstats.save`).

---

## License

[MIT](LICENSE)
