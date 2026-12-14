# Strata · 窗序

**Switch between VS Code projects and AI assistants on macOS. See which agent needs your attention.**

[简体中文](README.md) · English　|　[Watch the 30-second demo](https://bmbwaveforms.github.io/Strata/) · [Install](#install) · [MIT](LICENSE)

[![Watch Strata group VS Code windows and AI assistants by project](docs/poster.jpg)](https://bmbwaveforms.github.io/Strata/)

[▶ Watch the demo](https://bmbwaveforms.github.io/Strata/) · [Download MP4](https://bmbwaveforms.github.io/Strata/strata.mp4) · 30 seconds, 1080p60. Choose English in the subtitle menu. The demo uses fictional projects and simulated windows.

## Find the project you have in mind

Three VS Code windows can look almost identical in Mission Control. If you remember the project name, you can go straight to it.

1. Press **Control + Option + Space** and type `checkout-web`. Press Return when only one match remains.
2. Group your assistant with its editor. Strata groups an assistant automatically when its title matches a single project. Right-click a window to assign it manually, rename it or pin it.
3. Keep working while the floating panel tracks other projects. Click a task when it finishes or needs input to switch back to its window.

![Hover to expand the task panel, then click checkout-web to switch to it and clear its completion badge](media/agent.gif)

The floating panel refreshes about every two seconds while visible. Click the header, counters or empty space to expand or collapse it. Drag the header to move it. A completed task returns to idle after you successfully switch to its window through Strata. A new completion brings the badge back.

## Install

You need **macOS 14 or later**, Git and the Xcode Command Line Tools with Swift. Run `xcode-select --install` if needed and let the installation finish first. This release builds from source. The app interface is in Simplified Chinese.

```sh
git clone --depth 1 https://github.com/BMBWaveforms/Strata.git
cd Strata
./build.sh
open ./窗序.app
```

The main panel opens on first launch. Use the overlapping windows icon in the menu bar to reopen it. To keep the app, quit and move `窗序.app` to Applications before granting permissions. The script builds for your Mac’s architecture and signs the app locally with an ad hoc signature. Moving or rebuilding it may require a new permission grant.

**Multiple windows in one app?** Enable 窗序 in **System Settings → Privacy & Security → Accessibility** so it can identify individual windows, bring them forward and restore minimized windows. Screen Recording is unnecessary. Without Accessibility, Strata can still switch some local workspaces using the VS Code command line.

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Toggle the main panel | `⌃ ⌥ Space` |
| Select from the first or last row | `↓` / `↑` |
| Switch to the selection or the only search result | `Return` |
| Jump to one of the first nine results | `⌘1` – `⌘9` |
| Edit selected window / refresh / settings | `⌘E` / `⌘R` / `⌘,` |
| Go back / hide the panel / quit | `Esc` / `⌘W` / `⌘Q` |

The panel opens with no selection. Search by project, app, alias, title, path, pinyin or initials. If the global shortcut is taken, Strata tries `⌃⌥W` and then `⌃⌥J`. Check the lower-left corner for the active shortcut.

## Supported workflows

| Source | Window switching and task status |
| --- | --- |
| VS Code | Switch by project. Codex and Claude Code extension activity is matched by exact local workspace path. |
| Codex desktop, Claude Code in Claude desktop, WorkBuddy | Switch windows and see local activity aggregated by app. Strata asks you to choose when it cannot identify one window. |
| ChatGPT, Gemini, other editors and apps added in Settings | Switch standalone windows. Task detection does not cover ordinary chats, browser tabs or terminal sessions. |

Strata acts on macOS windows. Tabs, sidebar panels and conversations stay inside their parent windows. Reopen Strata or press `⌘R` to refresh the list. Task signals depend on local client events and may be delayed or unavailable. A completed run can still require review.

## Local data and permissions

- Strata runs locally without an account, API key or plug-in. It uses macOS window information and VS Code’s default `storage.json` file.
- Task monitoring is enabled by default. It queries SQLite indexes in `~/.codex` and `~/.workbuddy` in read-only mode and parses events from the ends of JSONL files there and in `~/.claude/projects`. These files can contain conversation text. Strata does not save or upload that text. Turn off **显示 Agent 任务状态** in Settings to stop further scans.
- Preferences can contain aliases, groups, paths and titles. Read receipts store a hash of the source and agent name plus the completion time. The floating panel uses a private WindowServer interface for blur and keeps a translucent background if the interface is unavailable.

## Development

Built with Swift, SwiftUI and AppKit, with no third-party packages. Run `./test.sh` to check search, grouping, event parsing and read receipts. The [Chinese guide](GUIDE.zh-CN.md#开发与验证) lists optional UI tests.

[Open an issue](https://github.com/BMBWaveforms/Strata/issues) or send a pull request. Include macOS and client versions and steps to reproduce. Remove private paths, project names and conversations from logs and screenshots first.

[MIT License](LICENSE) · BMBWaveforms
