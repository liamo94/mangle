# Roadmap

Ideas that are agreed in principle but not built yet. Each one says what's in the way.

## Opening several files at once

Today, Open With on several files opens only the first and says so in a toast. The editor holds
exactly two documents, the edit and the scratch pad (`EditorViewModel`: one on screen, one
parked), so there's nowhere to put a second file.

Ways to get there, smallest first:

1. **A file queue.** Keep the other files in a list and open the next one when the current one is
   saved or hidden, with "2 of 3" in the window subtitle and a palette command to skip ahead.
   Fits the one-document model. The catch: the queue has to survive the hotkey replacing the edit.
2. **Tabs in the editor.** Turn the edit document into a list of buffers (text, base text,
   language, selection, `TextFile`) with a tab strip or ⌃Tab switcher. `EditorBuffer` already
   holds most of a document's state, so `parked` would become an array. Drafts
   (`EditorDraft`, one JSON file per document) would need to save every open buffer.
3. **One window per file.** Closest to a normal editor, but Mangle's window handling (placement,
   the click-away rules, presentation mode, ⌃⌘ arrows) all assumes one editor window.

Tabs look like the best value: the queue is a stopgap, and several windows cut across too much.

Related things to decide on the way:

- Whether a document's file should survive quitting. Today the unsaved text does (as a draft),
  but the link to the file doesn't (the edit's `.file` origin, the scratch pad's `scratchFile`),
  so after a relaunch ⌘S on a restored edit copies to the clipboard again. Keeping it would need a
  security-scoped bookmark, because the sandbox grants access only until Mangle quits.
- What the global hotkey should do while files are open: replace the edit (today) or open a new
  tab for the selection.
