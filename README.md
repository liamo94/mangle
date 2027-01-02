<p align="center">
  <img src="Mangle/Assets.xcassets/AppIcon.appiconset/icon_128@2x.png" width="128" height="128" alt="Mangle icon">
</p>

<h1 align="center">Mangle</h1>

<p align="center">
  A menu bar text editor for macOS. Press a hotkey to open whatever you have selected, or what's on the clipboard, fix it up, and paste it back.
</p>

<p align="center">
  <a href="https://liamo.co/mangle"><img src="https://tools.applemarketingtools.com/api/badges/download-on-the-mac-app-store/black/en-us" height="48" alt="Download on the Mac App Store"></a>
</p>

<p align="center">
  <a href="https://github.com/liamo94/mangle/actions/workflows/build.yml"><img src="https://github.com/liamo94/mangle/actions/workflows/build.yml/badge.svg" alt="Build"></a>
</p>

![The Mangle editor showing syntax-highlighted TypeScript](docs/screenshots/editor.png)

## What it does

Mangle sits in the menu bar with no Dock icon. When you need to tidy some text, press **⌃⌘E** (or **⌘C** twice) and a floating editor opens with the text you had selected in the front app. If nothing is selected, it opens the clipboard instead. Edit it, then:

- **⌘S** saves it back to the clipboard and hides the editor
- **⌘↩** pastes it into the app you came from
- **Esc** hides the editor and keeps your changes for next time

Everything you save goes into a searchable history, and there's a separate scratch pad for your own notes.

## Features

### Editor

- Syntax highlighting for 25+ languages, detected automatically or set by hand
- **Format Code** (⇧⌘F) using a bundled copy of Prettier for JavaScript, TypeScript, JSON, CSS, SCSS, LESS, HTML, Markdown, YAML and GraphQL
- Multiple cursors (⌥⌘↑ / ⌥⌘↓), select next occurrence (⌘D), select all occurrences (⌃⌘G)
- Code folding, line moving and duplicating, toggle comment, expand/shrink selection
- Find (⌘F) and replace (⌥⌘F) with match case, whole word and regular expressions
- Go to line (⌃G), word wrap (⌥Z), zoom (⌘= / ⌘−)
- **Open in** VS Code, Cursor, Zed, Sublime Text, Nova, BBEdit, Xcode, TextEdit or Notes when you need more room

### Transforms

Press **⌘T** for the Transform menu. Each transform works on the selection, or the whole document if nothing is selected.

| Group | Transforms |
| --- | --- |
| Whitespace | Trim trailing whitespace, normalize or remove indentation, remove blank lines, tabs ↔ spaces |
| Cleanup | Straighten quotes, remove invisible characters |
| Case | UPPER, lower, Title Case, camelCase, snake_case, kebab-case, CONSTANT_CASE |
| Lines | Sort (plain or natural), remove duplicates, reverse, join, bullet, number, renumber lists |
| JSON | Pretty print, minify, sort keys, validate, escape/unescape as a string, decode JWT, copy JSON path (⌥⇧⌘C) |
| Encode / Decode | Base64, URL, HTML entities, Unix timestamp ↔ date |
| Line endings | Convert to LF, CRLF or CR |

### Command palette

Press **⌘K** to search every command, transform, language and setting by name. Type `:42` to jump to line 42.

### History

Press **⌃⌘H** to browse everything you've saved. Search it, filter by clipboard edits, scratch pads or pinned entries, and press **⌘1–⌘9** to paste one of the first nine straight into the app you came from. The menu bar's **Copy Recent** submenu shows the same list with a preview.

![The History window](docs/screenshots/history.png)

### Scratch pad

Press **⌃⌘N** for a notepad that keeps its text between uses. **⌘N** inside it starts a fresh one and moves the old one into history.

### Presentation mode

**⌥⌘P** enlarges the editor to most of the screen with large text and minimal chrome, for showing code to other people. Select lines to spotlight them and dim the rest, then use **→** and **←** to step the spotlight a line at a time. **Esc** drops the spotlight, and a second **Esc** leaves presentation mode.

### Window management

Move and size the editor or History from the keyboard: **⌃⌘ + arrow keys** to nudge, **⌃⇧⌘ + arrow keys** to snap between the corners, the middle of each edge and the centre of the screen (and on to the next screen), **⌃⌘=** / **⌃⌘−** to grow or shrink. In Settings you can choose where windows open and whether they hide, stay on top, or drop behind when you click another app.

## Keyboard shortcuts

These are the defaults. The three global shortcuts can be changed in Settings.

| Shortcut | Action |
| --- | --- |
| ⌃⌘E | Edit the selection or clipboard (global) |
| ⌘C ⌘C | Same as above (global, can be turned off) |
| ⌃⌘N | Open the scratch pad (global) |
| ⌃⌘H | Open History (global) |
| ⌘S | Save to clipboard and hide |
| ⌘↩ | Paste into the previous app |
| ⌘K | Command palette |
| ⌘T | Transform menu |
| ⇧⌘F | Format code |
| ⌘F | Find |
| ⌥⌘F | Find and replace |
| ⌥⌘P | Presentation mode |
| ⌥⌘W | Discard the current document (it's kept in history) |
| Esc | Hide the editor |

Pick **Show Keyboard Shortcuts** from the command palette for the full list.

## Install

Get Mangle free from the [Mac App Store](https://liamo.co/mangle), or download
[Mangle.dmg](https://github.com/liamo94/mangle/releases/latest/download/Mangle.dmg) from GitHub.
It needs macOS 26.2 or later. The App Store keeps its copy up to date. The download checks for a
new version once a day and installs it when Mangle quits; turn off **Install Updates
Automatically** in Settings to be asked first, or pick **Check for Updates…** from the menu bar.
[CHANGELOG.md](CHANGELOG.md) lists what changed in each version.

## Building from source

You'll need Xcode 26 or later.

```sh
git clone https://github.com/liamo94/mangle.git
cd mangle
open Mangle.xcodeproj
```

Select the **Mangle** scheme and run it. The **Mangle Direct** scheme builds the GitHub download:
the same app, plus [Sparkle](https://sparkle-project.org) for updates. To build from the command line without signing:

```sh
xcodebuild build \
  -project Mangle.xcodeproj \
  -scheme Mangle \
  -configuration Release \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO
```

### Permissions

On first launch, macOS asks you to give Mangle **Accessibility** access in System Settings → Privacy & Security → Accessibility. Mangle needs it to read the selected text in other apps and to paste back into them. Without it, the editor still opens with the clipboard contents.

## Privacy

The App Store version doesn't make network requests. The download makes one a day, to GitHub, to
check for a new version. It carries Mangle's version number and nothing about you or your Mac. History, drafts and
settings are stored locally in the app's sandbox container. You can pause history, cap its size, or clear it in Settings.
