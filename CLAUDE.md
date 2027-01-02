# Mangle

A macOS menu bar text editor (SwiftUI and AppKit, macOS 26.2+). A global hotkey opens the
selection or the clipboard in a floating editor, and ⌘↩ pastes the result back. README.md has the
features and shortcuts. The repo is still called Pastedit; the app was renamed.

## Layout

- `Mangle/Mangle.swift`: the app delegate, hotkeys, windows, the menu bar item.
- `Mangle/EditorView.swift`: the editor (NSTextView), most of the code.
- `Mangle/TextTransforms.swift`: every transform, as pure functions. Tested in `MangleTests/`.
- `Mangle/Folding.swift`, `Mangle/KeyboardLayout.swift`, `Mangle/WindowArrangement.swift`: the
  parts of the editor that can be reasoned about on their own.
- `Mangle/Prettier/`: a bundled copy of Prettier, run through JavaScriptCore. Don't edit it.
- `Vendor/Highlightr`: a vendored Swift package for syntax highlighting.
- Two app targets build the same sources. **Mangle** is the App Store build. **Mangle Direct** is
  the GitHub download: it adds Sparkle (`Mangle/Updates.swift`, code behind `#if DIRECT`) and has
  its own `Direct/Info.plist` and `Direct/Mangle.entitlements`. A change to one target's build
  settings or Info.plist goes in the other too; `scripts/check-direct-target.sh` (run in CI) fails
  if they drift apart. Sparkle must never reach the App Store target.

## Commands

```sh
# Build without signing, as CI does
xcodebuild build -project Mangle.xcodeproj -scheme Mangle -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""

# Unit tests (Swift Testing). They run inside the app, which skips its launch work when
# hosting tests (AppDelegate.isHostingTests), so it doesn't quit the installed copy.
xcodebuild test -project Mangle.xcodeproj -scheme Mangle -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
```

`MangleTests/` is a synchronized folder: a new `.swift` file there joins the test target without
touching the project file.

## Rules

- The target defaults to `MainActor` isolation. Pure logic that tests or background work call is
  marked `nonisolated`, like the types in `TextTransforms.swift`.
- A new transform goes in `TextTransforms` as a pure function, with a test, then gets wired into
  the Transform menu and the command palette.
- Keep the README's feature list and shortcut table in step with the code.
- Releases: `docs/RELEASING.md`. Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` for both
  Debug and Release. They're set once, on the project, so both app targets share them.

## Checking your work

Run the tests after any change to `TextTransforms.swift`, and add one for new logic there. For
anything else that can be split out as a pure function, do that and test it. For editor and window
behaviour, build, then say what the user should try, since global hotkeys and pasting into other
apps can't be driven from a test.
