# Changelog

What changed in each version of Mangle, newest first. The dates are when the version number was
set in this repo, which can be a few days before the App Store release.

## 1.9.0 (not released yet)

### Windows

- ⌃⇧⌘ and an arrow snap the editor or History to one of 9 places on the screen: the corners, the
  middle of each edge and the centre. From the last place on a side, it moves on to the next
  screen. It used to move the window 100 pt.
- ⌘K's Move Window commands go to the same 9 places, and there are new Snap Window Left, Right,
  Up and Down commands.
- The editor no longer grows by a title bar every time Mangle relaunches. Windows whose size was
  saved by an older version open the size they were.

### Settings

- Changes apply as you make them. Save and Cancel are gone, and Esc closes the window.
- Lowering the history limit trims History when Settings closes, so stepping down and back up
  loses nothing.
- A Font Size stepper. Shortcuts show in Apple's order (⌃⌘E, not ⌘⌃E).
- Light mode is readable. The cards, shortcut fields and buttons all show up.
- Clicking away from a shortcut being recorded cancels it, and a stray ⌘ or ⌃ combo after
  recording can't change a global hotkey.
- Turning Press ⌘C Twice to Edit on or off takes effect straight away.

### Find

- ⌘F opens Find on its own. ⌥⌘F or the chevron adds Replace.
- The count reads "1 of 4" as you type, and the current match has an outline.
- ⌘F with a word selected searches for that word. On a match Find itself selected, it keeps your
  search, so a regex stays a regex.
- Esc puts focus back in the text.

### Editor

- Wrapped lines indent under their first character, and the current-line highlight covers every
  row of a wrapped line. `${` no longer splits across two rows.
- The bottom bar drops items in a set order as the window narrows, and Plain Text gets a language
  chip.
- Paste names the app it pastes into ("Paste into Safari") in its tooltip and in ⌘K.
- Fold chevrons show on hover, or when something is folded.
- An empty scratch pad shows a hint.
- The keyboard shortcuts popover opens at any window width.
- ⌘K fits short windows. Its matching no longer picks letters out of unrelated words ("paste"
  used to list Set Appearance: System), and a title typed with its punctuation, like
  "Set Language: Py", matches.
- Light mode uses a darker teal for text, so Save, the caret and the current line number are
  easier to read.

### History

- Pinned and Recent sections, and a sidebar that widens with the window.
- While you search, the footer says how many entries match ("3 of 50").
- Line numbers sit on the right rows and scroll with the text.
- The right-click menu says Copy and Close, since it closes History.

### Also

- The download from GitHub updates itself. It checks once a day and installs a new version when
  Mangle quits, or asks first if you turn off Install Updates Automatically in Settings. The menu
  bar has Check for Updates…. Copies on 1.8.0 or older need this version downloaded by hand once.
- The menu bar menu says Settings… and Quit Mangle.

## 1.8.0 (2026-12-23)

- ⌃⌘ and an arrow move the editor and History (add ⇧ for bigger steps), and ⌃⌘= and ⌃⌘− make
  them bigger or smaller. ⌘K has Window commands for places and sizes, like "size 60".
- A When Clicking Away setting: Hide (the default), Stay on Top or Stay Behind.
- A Windows Open setting: Under Cursor, Center of Screen or Last Position. If the last position
  was on a display that's gone, the window opens at the cursor.
- ⌥⌘↑ and ⌥⌘↓ add a cursor above or below.
- Move, duplicate and delete line keep the line endings and the selection.
- The ⌘C and ⌘V that Mangle sends follow your keyboard layout.
- Format Code keeps a tab-indented document indented with tabs.
- ⌘, closes Settings when it's in front.
- Mangle is also on GitHub Releases as a notarized dmg.

## 1.7.0 (2026-11-20)

- Line numbers stay lined up while zooming. They used to slide sideways, and some zoom steps
  didn't change their size at all.

## 1.6.0 (2026-11-06)

- The menu bar items for the editor and scratch pad have clearer names, and a hint explains them.
- The status bar counts don't jiggle as they change.
- Fixes a stray caret left behind after zooming.
- The scratch pad no longer shows the Accessibility banner.

## 1.5.0 (2026-11-05)

- History has All, Clipboard, Scratch and Pinned tabs. ⌘[ and ⌘] switch between them, and long
  histories search and scroll without stutter.
- Unlimited History, and a history limit you type (any number from 1) in place of the 10 to 500
  stepper.
- A darker dark mode.
- The editor's title bar and bottom bar use the syntax theme's background, a shade darker.
- Zooming is fast, steps get bigger while you hold the key, and the top line stays put. The
  largest text size goes from 36 to 48 pt.
- ⌥⌘= and ⌥⌘− resize the editor window.
- The editor window is titled Mangle, with where the text came from underneath.

## 1.3.0 (2026-10-26)

The biggest update so far. These changes shipped across builds 9 to 13.

### New ways in

- Press ⌘C twice in any app to open what you copied. Turn it off in Settings if another app uses
  ⌘C ⌘C.
- The scratch pad (⌃⌘N, or ⌘N in the editor) is a blank document that keeps its text between
  launches.
- ⌘↩ pastes the result back into the app you came from.
- Presentation mode (⌥⌘P) shows large text without the clutter. Selecting lines spotlights them,
  ← and → step through them, ⌃⌘F goes full screen, and Fit Text to Window sizes the text to fill
  it.
- ⌥⌘W throws the document away and hides the editor. Unsaved text goes to History first.

### Editor

- A command palette (⌘K) for every command, with recent ones first. Type a number, or use ⌃G, to
  go to a line.
- Find has match case, whole word, a match count, ⌘G and ⇧⌘G, ⌘E and Replace.
- Multiple cursors. ⌘D adds the next occurrence and ⌃⌘G selects them all. Duplicate Line moved to
  ⇧⌘D.
- Many more transforms, and they work on the selection: whitespace, case, lines, line endings,
  URL, Base64 and HTML entity encoding, JSON (pretty-print, minify, sort keys, validate, escape), JWT decode,
  timestamps, straight quotes and invisible characters. Format Code handles JSON and HTML with
  Prettier.
- ⌘/ toggles comments, and ⌘] and ⌘[ indent and outdent.
- Code folding for `{…}` and `[…]` blocks, from the gutter or ⌥⌘← and ⌥⌘→. Copy JSON Path
  (⌥⇧⌘C) copies the path at the caret, like `data.users[0].email`.
- An indentation and line-ending menu that detects them and converts between them.
- Lists in Markdown and plain text continue when you press Return, and Tab nests them.
- Open In sends the document to VS Code, Cursor, Zed, Sublime Text, Nova, BBEdit, Xcode, TextEdit
  or Notes.
- Big documents are much faster to type in, scroll and highlight.
- Highlighting carries on through half-typed code, and colours function names and other parts
  that used to stay plain.

### History (was Recent Snippets)

- ⌘↩ pastes an entry into the app you came from, and ⌘1 to ⌘9 paste the first nine. ⌘P pins and
  ⌘Z undoes a delete. Start typing to search.
- Unsaved drafts survive a restart.
- The menu bar has a Copy Recent submenu with a preview of each entry.

### Settings

- Pick the editor font from any installed monospaced font, and separate light and dark syntax
  themes, with a preview.
- System, Light or Dark appearance.
- Default indentation, for text whose own can't be detected.
- Settings is laid out in sections and comes to the front when opened.

### Fixes

- Undo no longer carries over from the previous document.
- Editor shortcuts work with Caps Lock on.
- Opening a second copy of Mangle quits the first, so they no longer both answer the hotkeys.
- About 25 syntax themes showed gray in place of some colours, and choosing the Far theme
  crashed the app. Both are fixed.

## 1.2.0 (2026-07-21)

- A Word Wrap toggle.
- A banner tells you when Mangle needs Accessibility access to read the selected text. Without
  it, Mangle uses the clipboard.
- The editor and History hide when you switch to another app. Opening them again brings back an
  unsaved edit, or the History entry you were editing.
- New app and menu bar icons.

## 1.0 (2026-04-05)

The first release, on the Mac App Store.

- A global hotkey opens the selected text, or the clipboard, in a floating editor with syntax
  highlighting. Save (⌘S) puts the result on the clipboard.
- Line editing: select, duplicate, delete and move lines, delete to the start of the line, and
  indent with Tab.
- A Transform menu to format code, trim whitespace, change case and normalize indentation.
- Find, and zoom with ⌘= and ⌘−.
- Recent Snippets keeps what you've edited.
- Settings for the hotkeys, Launch at Login, tab size, the history limit and pausing history.
