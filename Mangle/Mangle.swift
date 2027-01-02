import SwiftUI
import AppKit
import Carbon
import Combine
import UniformTypeIdentifiers

@main
struct MangleApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            // ⌘, would otherwise open this empty placeholder scene, behind the floating editor.
            // Pressed again with Settings in front, it closes it.
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { appDelegate.toggleSettings() }
                    .keyboardShortcut(",")
            }
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    static weak var shared: AppDelegate?
    var editorWindow: NSWindow?
    var historyWindow: NSWindow?
    var settingsWindow: NSWindow?
    var hotKeyRef: EventHotKeyRef?
    var historyHotKeyRef: EventHotKeyRef?
    var scratchHotKeyRef: EventHotKeyRef?
    var editorViewModel = EditorViewModel()
    var historyManager = HistoryManager()
    private let recentPreview = RecentPreviewPanel()
    private let menuHint = MenuHintPanel()
    private weak var recentMenu: NSMenu?
    var statusItem: NSStatusItem?
    var eventHandlerInstalled = false
    /// Handles keys pressed in History; set by `HistoryView`. Returns nil when handled.
    var historyKeyHandler: ((NSEvent) -> NSEvent?)?
    var keyEventMonitor: Any?
    var clipboardChangeCountOnHide: Int = 0
    /// The app that was frontmost when the editor/history opened — Save & Paste returns to it,
    /// and so does focus when the last Mangle window hides.
    private var previousApp: NSRunningApplication?
    /// The last other app to come to the front. Opening Mangle from Spotlight or Raycast
    /// activates it before it shows anything, so by then it's frontmost itself.
    private var lastOtherApp: NSRunningApplication?
    /// Keeps the editor's title in step with what it's showing.
    private var titleObserver: AnyCancellable?
    /// What's on disk for each document (nil = no file), so unchanged drafts aren't rewritten
    /// every time the app loses focus.
    private var writtenEditDraft: EditorDraft?
    private var writtenScratchDraft: EditorDraft?
    private static let editorSizeKey = "EditorWindowSize"
    private static let historySizeKey = "HistoryWindowSize"
    /// Top-left corner of the editor or History, whichever moved last.
    private static let windowPositionKey = "WindowTopLeft"
    private static let takeOverNotification = Notification.Name("liamo.co.mangle.takeOver")
    /// Global monitor for the ⌘C ⌘C trigger (see `updateDoubleCopyMonitor`).
    private var doubleCopyMonitor: Any?
    private var lastCopyPress: Date = .distantPast
    /// The editor's frame before presentation mode enlarged it.
    private var frameBeforePresenting: NSRect?
    /// Runs once the editor has left full screen (see `exitFullScreen(then:)`).
    private var afterFullScreenExit: (() -> Void)?
    /// Between windowWillEnterFullScreen and its did/didFail. A toggle sent then can be ignored,
    /// so an exit asked for meanwhile waits for the window to arrive.
    private var isEnteringFullScreen = false
    /// Files Finder asked to open before launch finished (see `application(_:open:)`).
    private var pendingFiles: [URL] = []
    private var didFinishLaunching = false
    private static let editorCollectionBehavior: NSWindow.CollectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    
    /// `xcodebuild test` runs the unit tests inside this app. That copy must leave the installed
    /// one alone: no taking over, no hotkeys, no menu bar item, no writing drafts or history.
    static let isHostingTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        guard !Self.isHostingTests else { return }
        SettingsManager.shared.applyAppearance()

        // Two copies (say an Xcode build and the installed app) both receive the global
        // hotkeys, so each would open its own editor. The newest launch takes over — but only
        // once the old copy has exited, so its unsaved draft and history are on disk before
        // we read them and its hotkeys are free to register.
        // The sandbox blocks the quit Apple Event behind `terminate()`, so the request goes
        // out as a distributed notification that every copy listens for.
        let ownPID = String(ProcessInfo.processInfo.processIdentifier)
        // Only a newer copy of this same app wins, so two launched together (login item and a
        // manual open) don't quit each other.
        DistributedNotificationCenter.default().addObserver(forName: Self.takeOverNotification, object: nil, queue: .main) { note in
            guard let sender = (note.object as? String).flatMap(pid_t.init),
                  let other = NSRunningApplication(processIdentifier: sender),
                  other.bundleIdentifier == Bundle.main.bundleIdentifier,
                  Self.launched(.current, before: other) else { return }
            NSApp.terminate(nil)
        }
        let others = Bundle.main.bundleIdentifier.map {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0)
                .filter { $0 != NSRunningApplication.current }
        } ?? []
        guard !others.isEmpty else {
            finishLaunching()
            return
        }
        DistributedNotificationCenter.default().postNotificationName(Self.takeOverNotification, object: ownPID, userInfo: nil, deliverImmediately: true)
        others.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(3)
        func waitForExit() {
            if others.allSatisfy(\.isTerminated) || Date() >= deadline {
                historyManager.reload()
                finishLaunching()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { waitForExit() }
            }
        }
        waitForExit()
    }

    /// Launch order, with the process ID breaking a tie (or a missing launch date).
    private static func launched(_ a: NSRunningApplication, before b: NSRunningApplication) -> Bool {
        if let dateA = a.launchDate, let dateB = b.launchDate, dateA != dateB { return dateA < dateB }
        return a.processIdentifier < b.processIdentifier
    }

    private func finishLaunching() {
        // Unsaved text from the previous run goes straight back into the two documents; the
        // next hotkey press brings it back under the same rules as a hidden editor.
        let drafts = EditorDraft.load()
        writtenEditDraft = drafts.edit
        writtenScratchDraft = drafts.scratch
        if let edit = drafts.edit {
            editorViewModel.set(edit.buffer, scratch: false)
            editorViewModel.origin = .restored
            clipboardChangeCountOnHide = edit.clipboardChangeCount
        }
        if let scratch = drafts.scratch {
            editorViewModel.set(scratch.buffer, scratch: true)
        }
        
        // Setup settings callback
        SettingsManager.shared.onShortcutsChanged = { [weak self] in
            self?.reregisterHotkeys()
            self?.updateMenuShortcuts()
            self?.updateDoubleCopyMonitor()
        }
        
        // Listen for clear-history requests from Settings UI
        NotificationCenter.default.addObserver(
            self, selector: #selector(clearHistory),
            name: .clearHistory, object: nil
        )
        
        // Register global hotkeys
        registerGlobalHotkey()
        updateDoubleCopyMonitor()
        
        // Create menu bar icon
        setupMenuBar()
        
        // Window keys (⌃⌘ and ⌃⇧⌘ arrows, ⌃⌘= / ⌃⌘−) in the editor and History, then History's
        // own keys (see `HistoryView.handleKey`).
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = event.window,
                  window === self.editorWindow || window === self.historyWindow else { return event }
            if let arrangement = WindowArrangement.forKey(event) {
                // A held snap would race across the screens: one place a press.
                if case .snap = arrangement, event.isARepeat { return nil }
                self.arrange(window, arrangement, held: event.isARepeat)
                return nil
            }
            guard window === self.historyWindow, let handler = self.historyKeyHandler else { return event }
            return handler(event)
        }
        
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app != NSRunningApplication.current else { return }
            self.lastOtherApp = app
            if SettingsManager.shared.clickAway == .stayBehind { self.dropBehind(app) }
        }
        
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification, object: nil
        )
        
        // Hide editor/history when user switches to another app
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidResignActive),
            name: NSApplication.didResignActiveNotification, object: nil
        )
        
        // Register with macOS Accessibility. The prompt call triggers the OS dialog (which adds Mangle
        // to the Settings list). The AX read attempt below also forces TCC registration even if the
        // dialog is suppressed. Both are safe no-ops when permission is already granted.
        let axOptions = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(axOptions)
        let sysEl = AXUIElementCreateSystemWide()
        var _unused: CFTypeRef?
        AXUIElementCopyAttributeValue(sysEl, kAXFocusedApplicationAttribute as CFString, &_unused)
        
        // Hide dock icon for a cleaner utility app experience
        NSApp.setActivationPolicy(.accessory)

        didFinishLaunching = true
        if !pendingFiles.isEmpty {
            openFiles(pendingFiles)
            pendingFiles = []
        }
    }

    /// Finder's Open With, or a file dropped on the app icon. A cold launch can deliver this
    /// before `finishLaunching` has run (it may be waiting for an older copy to quit), so the
    /// files wait until then.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !Self.isHostingTests else { return }
        if didFinishLaunching { openFiles(urls) } else { pendingFiles += urls }
    }

    /// Opens a file's text as the edit document. There's only one edit document, so of
    /// several files only the first opens.
    private func openFiles(_ urls: [URL]) {
        guard let url = urls.first else { return }
        let name = url.lastPathComponent
        // Opening the file that's already open, with unsaved changes, brings those back
        // rather than replacing them with what's on disk.
        if case .file(let open) = editorViewModel.origin, open.url == url,
           editorViewModel.buffer(scratch: false).isDirty {
            rememberFrontmostApp()
            let anchor = visibleWindowFrame()
            closeHistory()
            resumeEdit(replacing: anchor)
            return
        }
        let text: String, file: TextFile
        do {
            (text, file) = try OpenedFile.read(url)
        } catch OpenedFile.ReadError.tooLarge {
            showToast("\(name) is too large to open")
            return
        } catch OpenedFile.ReadError.notText {
            showToast("\(name) isn't a text file")
            return
        } catch {
            showToast("Couldn't read \(name)")
            return
        }
        rememberFrontmostApp()
        let anchor = visibleWindowFrame()
        closeHistory()
        // Past the size where highlighting stalls, leave it to `detectLanguage` (plain text).
        let language = text.utf16.count > EditorViewModel.highlightLimit
            ? nil : OpenedFile.language(forExtension: url.pathExtension)
        openEdit(text, origin: .file(file), language: language, replacing: anchor)
        if urls.count > 1 { showToast("Opened \(name) only: Mangle edits one file at a time") }
    }
    
    /// Opening Mangle while it's already running (Spotlight, Raycast, Finder) shows the
    /// scratch pad, since there's no Dock icon or window for macOS to bring back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // `showScratch` hides a scratch pad that's already in front; opening the app shouldn't.
        if !(editorWindow?.isKeyWindow == true && editorViewModel.isScratch) { showScratch() }
        return false
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        guard !Self.isHostingTests else { return }
        historyManager.flush()
        saveDraft()
        if let monitor = doubleCopyMonitor {
            NSEvent.removeMonitor(monitor)
            doubleCopyMonitor = nil
        }
        if let monitor = keyEventMonitor {
            NSEvent.removeMonitor(monitor)
            keyEventMonitor = nil
        }
    }
    
    func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem?.button {
            if let img = NSImage(named: "MenuBarIcon") {
                img.isTemplate = true
                img.size = NSSize(width: 18, height: 18)
                button.image = img
            } else {
                button.image = NSImage(systemSymbolName: "curlybraces", accessibilityDescription: "Mangle")
            }
        }
        
        updateMenuShortcuts()
    }
    
    func updateMenuShortcuts() {
        let menu = NSMenu()
        menu.delegate = self
        
        let settings = SettingsManager.shared
        
        let editorItem = NSMenuItem(title: "Edit Selection or Clipboard", action: #selector(showEditorFromMenu), keyEquivalent: settings.editorShortcut.keyEquivalent)
        editorItem.keyEquivalentModifierMask = settings.editorShortcut.cocoaModifiers
        // A hint shown by `menuHint` (see `menu(_:willHighlight:)`).
        editorItem.representedObject = "Opens the text selected in the front app, or the clipboard if nothing is selected."
        menu.addItem(editorItem)
        
        let scratchItem = NSMenuItem(title: "Open Scratch Pad", action: #selector(showScratch), keyEquivalent: settings.scratchShortcut.keyEquivalent)
        scratchItem.keyEquivalentModifierMask = settings.scratchShortcut.cocoaModifiers
        scratchItem.representedObject = "A notepad for your own notes. It keeps its text between uses."
        menu.addItem(scratchItem)
        
        let historyItem = NSMenuItem(title: "Open History", action: #selector(showHistory), keyEquivalent: settings.historyShortcut.keyEquivalent)
        historyItem.keyEquivalentModifierMask = settings.historyShortcut.cocoaModifiers
        menu.addItem(historyItem)
        
        // Filled in each time it opens (see `menuNeedsUpdate`).
        let recentMenu = NSMenu(title: "Copy Recent")
        recentMenu.delegate = self
        self.recentMenu = recentMenu
        let recentItem = NSMenuItem(title: "Copy Recent", action: nil, keyEquivalent: "")
        recentItem.submenu = recentMenu
        menu.addItem(recentItem)
        
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Settings...", action: #selector(showSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        
        statusItem?.menu = menu
    }
    
    /// The Copy Recent submenu: the first few snippets, in History's order.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === recentMenu else { return }
        menu.removeAllItems()
        let entries = historyManager.entries
        let ordered = entries.filter(\.isPinned) + entries.filter { !$0.isPinned }
        guard !ordered.isEmpty else {
            let empty = NSMenuItem(title: "No Snippets Yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }
        let font = SettingsManager.shared.editorFont.nsFont(size: 12)
        for (index, entry) in ordered.prefix(9).enumerated() {
            let meta = historyManager.meta(for: entry)
            var title = meta.preview
            if title.count > 40 { title = String(title.prefix(39)) + "…" }
            if title.isEmpty { title = "(whitespace)" }
            // Unmodified digits work while the submenu is open, like History's ⌘1…⌘9.
            let item = NSMenuItem(title: title, action: #selector(copyRecent(_:)), keyEquivalent: "\(index + 1)")
            item.keyEquivalentModifierMask = []
            item.attributedTitle = NSAttributedString(string: title, attributes: [.font: font])
            item.subtitle = recentSubtitle(entry, meta: meta)
            item.target = self
            item.representedObject = entry.id
            item.image = recentIcon(entry, meta: meta)
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem.separator())
        let all = NSMenuItem(title: "Show All…", action: #selector(showHistory), keyEquivalent: "")
        all.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: nil)
        all.target = self
        menu.addItem(all)
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        if let hint = item?.representedObject as? String {
            menuHint.schedule(hint)
        } else {
            menuHint.hide()
        }
        guard let id = item?.representedObject as? UUID,
              let entry = historyManager.entries.first(where: { $0.id == id }) else {
            recentPreview.hide()
            return
        }
        let language = entry.language ?? historyManager.meta(for: entry).detectedLanguage
        // The submenu opens level with its item, so its top is below the top of the menu it came from.
        let submenu = RecentPreviewPanel.menuWindows().min { $0.frame.maxY < $1.frame.maxY }
        recentPreview.show(entry, language: language, beside: submenu)
    }
    
    func menuDidClose(_ menu: NSMenu) {
        recentPreview.hide()
        menuHint.hide()
    }
    
    /// "2m ago · Swift · 12 lines", matching History's rows.
    private func recentSubtitle(_ entry: HistoryEntry, meta: HistoryEntryMeta) -> String {
        var parts = [formatRelativeDate(entry.timestamp)]
        let language = entry.language ?? meta.detectedLanguage
        if language != "plaintext" { parts.append(EditorView.languageLabel(language)) }
        parts.append(meta.lines == 1 ? "1 line" : "\(meta.lines) lines")
        return parts.joined(separator: " · ")
    }

    /// A pin for pinned snippets, otherwise the language's dot (grey for plain text).
    private func recentIcon(_ entry: HistoryEntry, meta: HistoryEntryMeta) -> NSImage? {
        if entry.isPinned {
            let pin = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "Pinned")
            return pin?.withSymbolConfiguration(.init(paletteColors: [AppTheme.teal]))
        }
        let language = entry.language ?? meta.detectedLanguage
        let color = language == "plaintext" ? NSColor.tertiaryLabelColor : NSColor(EditorView.languageColor(language))
        return NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.midX - 4, y: rect.midY - 4, width: 8, height: 8)).fill()
            return true
        }
    }
    
    @objc private func copyRecent(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let entry = historyManager.entries.first(where: { $0.id == id }) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(entry.text, forType: .string)
        showToast("Copied to clipboard")
    }
    
    @objc func showEditorFromMenu() {
        showEditor(fromMenu: true)
    }
    
    // MARK: - Opening and hiding
    
    /// The scratch shortcut: shows the scratch pad as you left it (blank the first time).
    /// Pressed while it's frontmost, it hides; pressed over the edit, it switches to it.
    @objc func showScratch() {
        let vm = editorViewModel
        if editorWindow?.isKeyWindow == true {
            if vm.isScratch {
                dismissEditor()
            } else {
                vm.show(scratch: true)
                focusEditorTextView()
            }
            return
        }
        rememberFrontmostApp()
        let anchor = visibleWindowFrame()
        closeHistory()
        vm.show(scratch: true)
        presentEditorWindow(replacing: anchor)
    }
    
    /// ⌘N: a blank scratch pad, keeping the current one's unsaved text in history.
    func newScratch() {
        let scratch = editorViewModel.buffer(scratch: true)
        if scratch.isDirty { stash(scratch.text, isScratch: true) }
        editorViewModel.loadScratch()
        presentEditorWindow(replacing: visibleWindowFrame())
    }
    
    /// Shows `text` as the edit document, keeping an unsaved edit it replaces in history.
    /// (The scratch pad is a separate document, so it's untouched.)
    private func openEdit(_ text: String, origin: EditorOrigin, language: String? = nil,
                          sourceEntryID: UUID? = nil, replacing anchor: NSRect?) {
        let edit = editorViewModel.buffer(scratch: false)
        if edit.isDirty { stash(edit.text, isScratch: false) }
        editorViewModel.load(text, language: language)
        editorViewModel.sourceEntryID = sourceEntryID
        editorViewModel.origin = origin
        presentEditorWindow(replacing: anchor)
    }
    
    /// Brings back the edit document as it was left. (Undo history only survives when the
    /// edit was still on screen, not when it was parked behind the scratch pad.)
    private func resumeEdit(replacing anchor: NSRect?) {
        // A file keeps its name: ⌘S still saves to it.
        if !editorViewModel.origin.isFile, editorViewModel.buffer(scratch: false).isDirty {
            editorViewModel.origin = .restored
        }
        editorViewModel.show(scratch: false)
        presentEditorWindow(replacing: anchor)
    }
    
    /// Saves text that's about to be replaced to history, so starting something new never
    /// loses work.
    private func stash(_ text: String, isScratch: Bool) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if SettingsManager.shared.pauseHistory {
            showToast("History is paused — previous text not kept")
            return
        }
        historyManager.addEntry(text, isScratch: isScratch)
        showToast(isScratch ? "Scratch saved to History" : "Previous edit saved to History")
    }
    
    /// ⌥⌘W: throws away the document on screen and hides the editor. Unsaved text still
    /// goes to history first — ⌥⌘W is also "Close All", so it's easy to press by habit.
    /// Unlike Esc, it doesn't return to History when the edit came from there.
    func discardDocument() {
        let current = editorViewModel.buffer(scratch: editorViewModel.isScratch)
        if current.isDirty { stash(current.text, isScratch: editorViewModel.isScratch) }
        closeHistory()
        dismissEditor()
        editorViewModel.discard()
    }
    
    /// Hides the editor at the user's request (Esc, ⌘W, the close button, the hotkey again).
    func dismissEditor() {
        closeEditor()
        returnFocusIfIdle()
    }
    
    /// Once no Mangle window is showing, hands focus back to the app the user came from —
    /// otherwise Mangle stays active with nothing to type into until they click somewhere.
    private func returnFocusIfIdle() {
        DispatchQueue.main.async { [self] in
            guard NSApp.isActive,
                  ![editorWindow, historyWindow, settingsWindow].contains(where: { $0?.isVisible == true }) else { return }
            if let app = previousApp, !app.isTerminated {
                app.activate()
            } else {
                NSApp.hide(nil)
            }
        }
    }
    
    // MARK: - Presentation mode
    
    /// Large text and minimal chrome for showing something to others. The window grows to
    /// most of the screen and stays up when another app is clicked.
    func togglePresentation() {
        guard let window = editorWindow else { return }
        if editorViewModel.isPresenting {
            endPresentation(animate: true)
            return
        }
        frameBeforePresenting = window.frame
        editorViewModel.isPresenting = true
        // Normal level so the app being demoed can come in front; the editor stays behind it
        // rather than hiding, and the hotkey brings it back.
        window.level = .normal
        let screen = (window.screen ?? screenAtCursor()).visibleFrame
        let size = NSSize(width: (screen.width * 0.8).rounded(), height: (screen.height * 0.85).rounded())
        let frame = NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2, width: size.width, height: size.height)
        window.setFrame(frame, display: true, animate: true)
    }
    
    // MARK: - Arranging windows from the keyboard
    
    /// Moves or sizes the editor or History (see `WindowArrangement`). Nudges jump so a held
    /// key keeps up; sizes, places and snaps animate, except while a key is held.
    func arrange(_ window: NSWindow, _ arrangement: WindowArrangement, held: Bool = false) {
        guard window === editorWindow || window === historyWindow, window.isVisible,
              !window.styleMask.contains(.fullScreen), !(window === editorWindow && isEnteringFullScreen) else { return }
        let isHistory = window === historyWindow
        let area = (window.screen ?? screenAtCursor()).visibleFrame
        let minSize = NSSize(width: max(window.minSize.width, isHistory ? 600 : 400),
                             height: max(window.minSize.height, isHistory ? 400 : 300))
        let current = window.frame
        let frame: NSRect
        switch arrangement {
        case .nudge(let dx, let dy):
            frame = WindowGeometry.nudged(current, dx: dx, dy: dy, areas: NSScreen.screens.map(\.visibleFrame))
        case .snap(let direction):
            frame = WindowGeometry.snapped(current, direction, areas: NSScreen.screens.map(\.visibleFrame))
        case .step(let direction):
            frame = WindowGeometry.stepped(current, direction: direction, held: held, minSize: minSize, in: area)
        case .size(let size):
            frame = WindowGeometry.sized(current, to: size, history: isHistory, minSize: minSize, in: area)
        case .place(let place):
            frame = WindowGeometry.placed(current, at: place, in: area)
        }
        guard frame != current else { return }
        let animate: Bool
        if case .nudge = arrangement { animate = false } else { animate = !held }
        window.setFrame(frame, display: true, animate: animate)
        rememberSize(of: window, key: isHistory ? Self.historySizeKey : Self.editorSizeKey)
    }
    
    private func endPresentation(animate: Bool) {
        guard editorViewModel.isPresenting else { return }
        if exitFullScreen(then: { [weak self] in self?.endPresentation(animate: animate) }) { return }
        editorViewModel.isPresenting = false
        editorWindow?.level = .floating
        if let frame = frameBeforePresenting, let window = editorWindow {
            window.setFrame(frame, display: true, animate: animate && window.isVisible)
        }
        frameBeforePresenting = nil
    }
    
    /// While presenting: native full screen, filling the display on its own Space with the
    /// menu bar and Dock out of the way.
    func togglePresentationFullScreen() {
        guard let window = editorWindow, editorViewModel.isPresenting, afterFullScreenExit == nil, !isEnteringFullScreen else { return }
        // Full screen needs a primary window; the editor is normally auxiliary, so it can
        // open over other apps' full-screen Spaces.
        if !window.styleMask.contains(.fullScreen) { window.collectionBehavior = [.fullScreenPrimary] }
        window.toggleFullScreen(nil)
    }
    
    /// Leaves full screen and runs `then` once the window is back in place. False (and
    /// `then` isn't run) when the editor isn't full screen. Asked again mid-exit (Esc twice,
    /// Esc then ⌘W), it queues `then` rather than toggling back into full screen. Asked while
    /// entering, it leaves once the window has arrived.
    private func exitFullScreen(then: @escaping () -> Void) -> Bool {
        if let pending = afterFullScreenExit {
            afterFullScreenExit = { pending(); then() }
            return true
        }
        guard let window = editorWindow, isEnteringFullScreen || window.styleMask.contains(.fullScreen) else { return false }
        afterFullScreenExit = then
        if !isEnteringFullScreen { window.toggleFullScreen(nil) }
        return true
    }
    
    func windowWillEnterFullScreen(_ notification: Notification) {
        guard notification.object as? NSWindow === editorWindow else { return }
        isEnteringFullScreen = true
    }
    
    func windowDidEnterFullScreen(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === editorWindow else { return }
        isEnteringFullScreen = false
        if afterFullScreenExit != nil { window.toggleFullScreen(nil) }
    }
    
    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        guard window === editorWindow else { return }
        isEnteringFullScreen = false
        window.collectionBehavior = Self.editorCollectionBehavior
        let then = afterFullScreenExit
        afterFullScreenExit = nil
        then?()
    }
    
    func windowDidExitFullScreen(_ notification: Notification) {
        guard notification.object as? NSWindow === editorWindow else { return }
        editorWindow?.collectionBehavior = Self.editorCollectionBehavior
        let then = afterFullScreenExit
        afterFullScreenExit = nil
        then?()
    }
    
    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        guard window === editorWindow else { return }
        let then = afterFullScreenExit
        afterFullScreenExit = nil
        then?()
    }
    
    @objc func appDidResignActive() {
        clipboardChangeCountOnHide = NSPasteboard.general.changeCount
        rememberSize(of: editorWindow, key: Self.editorSizeKey)
        rememberSize(of: historyWindow, key: Self.historySizeKey)
        // The When Clicking Away setting can keep both up; while presenting, clicking another
        // app (to run a demo) mustn't hide the editor either.
        if SettingsManager.shared.clickAway == .hide {
            if !editorViewModel.isPresenting { editorWindow?.orderOut(nil) }
            historyWindow?.orderOut(nil)
        }
        saveDraft()
    }
    
    /// Back to floating after Stay Behind dropped the windows to the normal level. Clicking
    /// back into a window that stayed up makes the app just left the one Save & Paste returns to.
    @objc func appDidBecomeActive() {
        guard SettingsManager.shared.clickAway != .hide else { return }
        if let app = lastOtherApp, !app.isTerminated { previousApp = app }
        if !editorViewModel.isPresenting { editorWindow?.level = .floating }
        historyWindow?.level = .floating
    }
    
    /// Stay Behind: the editor and History drop to the normal level, just behind the top window
    /// of the app that was clicked, where an ordinary window would be left.
    private func dropBehind(_ app: NSRunningApplication) {
        let windows = [editorWindow, historyWindow].compactMap { $0 }.filter(\.isVisible)
        guard !windows.isEmpty else { return }
        // Front to back; window numbers, owners and layers need no screen-recording access.
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let front = info.first {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0
        }?[kCGWindowNumber as String] as? Int
        for window in windows {
            window.level = .normal
            if let front { window.order(.below, relativeTo: front) }
        }
    }
    
    // MARK: - ⌘C ⌘C trigger
    
    /// Installs or removes the global key monitor for ⌘C ⌘C. Global monitors only see
    /// other apps' key events and only receive them once Accessibility access is granted,
    /// which the app already asks for — no extra permission needed.
    func updateDoubleCopyMonitor() {
        let enabled = SettingsManager.shared.doubleCopyOpensEditor
        if enabled, doubleCopyMonitor == nil {
            doubleCopyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handleGlobalKeyDown(event)
            }
        } else if !enabled, let monitor = doubleCopyMonitor {
            NSEvent.removeMonitor(monitor)
            doubleCopyMonitor = nil
        }
        // A monitor installed before Accessibility was granted may never receive events;
        // once access arrives, reinstall it.
        if enabled, !AXIsProcessTrusted() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self else { return }
                if AXIsProcessTrusted() {
                    if let monitor = self.doubleCopyMonitor { NSEvent.removeMonitor(monitor) }
                    self.doubleCopyMonitor = nil
                }
                self.updateDoubleCopyMonitor()
            }
        }
    }
    
    private static let doubleCopyInterval: TimeInterval = 0.4
    /// Marks the ⌘C the editor hotkey posts, so the double-copy monitor doesn't count it.
    private static let syntheticEventTag: Int64 = 0x4D616E67
    
    private func handleGlobalKeyDown(_ event: NSEvent) {
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == Self.syntheticEventTag {
            lastCopyPress = .distantPast
            return
        }
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        // Match the character, not the key code, so ⌘C works on non-QWERTY layouts.
        guard mods == .command, !event.isARepeat,
              event.charactersIgnoringModifiers?.lowercased() == "c" else {
            lastCopyPress = .distantPast
            return
        }
        let now = Date()
        if now.timeIntervalSince(lastCopyPress) <= Self.doubleCopyInterval {
            lastCopyPress = .distantPast   // a third press starts a new pair
            openEditorFromDoubleCopy()
        } else {
            lastCopyPress = now
        }
    }
    
    /// The second ⌘C is still being handled by the source app, so wait (briefly) for the
    /// pasteboard to update before reading it.
    private func openEditorFromDoubleCopy() {
        let pasteboard = NSPasteboard.general
        let changeCountAtPress = pasteboard.changeCount
        let deadline = Date().addingTimeInterval(0.15)
        func finish() {
            guard let text = pasteboard.string(forType: .string), !text.isEmpty else {
                showToast("Nothing to edit — copy some text first")
                return
            }
            rememberFrontmostApp()
            let anchor = visibleWindowFrame()
            closeHistory()
            openEdit(text, origin: .clipboard, replacing: anchor)
        }
        func poll() {
            if pasteboard.changeCount != changeCountAtPress || Date() >= deadline {
                finish()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { poll() }
            }
        }
        poll()
    }
    
    private func rememberFrontmostApp() {
        if let app = NSWorkspace.shared.frontmostApplication, app != NSRunningApplication.current {
            previousApp = app
        } else if let app = lastOtherApp {
            previousApp = app
        }
    }
    
    /// Persists both documents so they survive quitting: the edit while it's unsaved, the
    /// scratch pad while it has anything in it.
    private func saveDraft() {
        let vm = editorViewModel
        let edit = vm.buffer(scratch: false)
        let editDraft = edit.isDirty && !edit.text.isEmpty
            ? EditorDraft(edit, clipboardChangeCount: clipboardChangeCountOnHide, isScratch: false) : nil
        if editDraft != writtenEditDraft {
            if let editDraft { editDraft.save() } else { EditorDraft.clear(scratch: false) }
            writtenEditDraft = editDraft
        }
        let scratch = vm.buffer(scratch: true)
        // The scratch pad's draft doesn't use the clipboard count, so leave it out of the
        // comparison — otherwise every copy elsewhere would rewrite it.
        let scratchDraft = scratch.text.isEmpty ? nil : EditorDraft(scratch, clipboardChangeCount: 0, isScratch: true)
        if scratchDraft != writtenScratchDraft {
            if let scratchDraft { scratchDraft.save() } else { EditorDraft.clear(scratch: true) }
            writtenScratchDraft = scratchDraft
        }
    }
    
    @objc func clearHistory() {
        historyManager.clearHistory()
    }
    
    /// ⌘,: opens Settings, or closes it (dropping unsaved changes, like Cancel) when it's
    /// already in front — a sheet over it, like Clear History's confirmation, counts too.
    func toggleSettings() {
        if let window = settingsWindow, window.isVisible,
           NSApp.keyWindow === window || NSApp.keyWindow?.sheetParent === window {
            window.close()
            returnFocusIfIdle()
        } else {
            showSettings()
        }
    }
    
    @objc func showSettings() {
        if exitFullScreen(then: { [weak self] in self?.showSettings() }) { return }
        closeEditor()
        closeHistory()
        
        if let window = settingsWindow {
            // Fresh view each time so edits abandoned with Cancel don't linger in @State.
            let screen = screenAtCursor()
            window.setContentSize(settingsContentSize(on: screen))
            window.contentView = NSHostingView(rootView: ScrollView { SettingsView() })
            SettingsManager.shared.applyAppearance()
            centerWindow(window, on: screen)
            bringSettingsForward(window)
        } else {
            createSettingsWindow()
        }
    }
    
    /// Activates Mangle before ordering front: `NSApp.activate(ignoringOtherApps:)` has no
    /// effect on macOS 14+, which left a reopened Settings behind the frontmost app.
    private func bringSettingsForward(_ window: NSWindow) {
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        window.makeKeyAndOrderFront(nil)
    }
    
    /// Fits the Settings content, but leaves it to scroll rather than run off a short screen.
    private func settingsContentSize(on screen: NSScreen) -> NSSize {
        let fitting = NSHostingView(rootView: SettingsView()).fittingSize
        return NSSize(width: fitting.width, height: min(fitting.height, screen.visibleFrame.height - 40))
    }
    
    func createSettingsWindow() {
        let screen = screenAtCursor()
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: settingsContentSize(on: screen)),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        
        centerWindow(window, on: screen)
        window.title = "Mangle Settings"
        window.backgroundColor = AppTheme.windowBG
        // Let the title bar show the background colour instead of the system's lighter one.
        window.titlebarAppearsTransparent = true
        window.contentView = NSHostingView(rootView: ScrollView { SettingsView() })
        window.isReleasedWhenClosed = false
        // Like the editor: open on the current Space (or over a full-screen app), not the
        // Space Settings was last shown on.
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        // Settings previews the appearance before Save; closing any other way drops the preview.
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            SettingsManager.shared.applyAppearance()
        }
        
        self.settingsWindow = window
        bringSettingsForward(window)
    }
    
    func registerGlobalHotkey() {
        // Only install the event handler once
        if !eventHandlerInstalled {
            var eventType = EventTypeSpec()
            eventType.eventClass = OSType(kEventClassKeyboard)
            eventType.eventKind = OSType(kEventHotKeyPressed)
            
            InstallEventHandler(
                GetApplicationEventTarget(),
                { (nextHandler, theEvent, userData) -> OSStatus in
                    var hotKeyID = EventHotKeyID()
                    GetEventParameter(theEvent,
                                      EventParamName(kEventParamDirectObject),
                                      EventParamType(typeEventHotKeyID),
                                      nil,
                                      MemoryLayout<EventHotKeyID>.size,
                                      nil,
                                      &hotKeyID)
                    
                    let appDelegate = Unmanaged<AppDelegate>.fromOpaque(userData!).takeUnretainedValue()
                    
                    if hotKeyID.id == 1 {
                        appDelegate.showEditor()
                    } else if hotKeyID.id == 2 {
                        appDelegate.showHistory()
                    } else if hotKeyID.id == 3 {
                        appDelegate.showScratch()
                    }
                    
                    return noErr
                },
                1,
                &eventType,
                Unmanaged.passUnretained(self).toOpaque(),
                nil
            )
            eventHandlerInstalled = true
        }
        
        registerHotkeys()
    }
    
    func reregisterHotkeys() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let ref = historyHotKeyRef {
            UnregisterEventHotKey(ref)
            historyHotKeyRef = nil
        }
        if let ref = scratchHotKeyRef {
            UnregisterEventHotKey(ref)
            scratchHotKeyRef = nil
        }
        registerHotkeys()
    }
    
    private func registerHotkeys() {
        let settings = SettingsManager.shared
        
        var hotKeyID1 = EventHotKeyID()
        hotKeyID1.signature = OSType("QEDT".fourCharCodeValue)
        hotKeyID1.id = 1
        let status1 = RegisterEventHotKey(settings.editorShortcut.keyCode, settings.editorShortcut.modifiers, hotKeyID1, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status1 != noErr {
            DispatchQueue.main.async { self.showToast("⚠️ Edit Selection shortcut conflict") }
        }
        
        var hotKeyID2 = EventHotKeyID()
        hotKeyID2.signature = OSType("HIST".fourCharCodeValue)
        hotKeyID2.id = 2
        let status2 = RegisterEventHotKey(settings.historyShortcut.keyCode, settings.historyShortcut.modifiers, hotKeyID2, GetApplicationEventTarget(), 0, &historyHotKeyRef)
        if status2 != noErr {
            DispatchQueue.main.async { self.showToast("⚠️ History shortcut conflict") }
        }
        
        var hotKeyID3 = EventHotKeyID()
        hotKeyID3.signature = OSType("SCRT".fourCharCodeValue)
        hotKeyID3.id = 3
        let status3 = RegisterEventHotKey(settings.scratchShortcut.keyCode, settings.scratchShortcut.modifiers, hotKeyID3, GetApplicationEventTarget(), 0, &scratchHotKeyRef)
        if status3 != noErr {
            DispatchQueue.main.async { self.showToast("⚠️ Scratch Pad shortcut conflict") }
        }
    }
    
    /// The history shortcut. Pressed while History is frontmost, it hides it.
    @objc func showHistory() {
        if historyWindow?.isKeyWindow == true {
            closeHistory()
            returnFocusIfIdle()
            return
        }
        // Out of full screen first: hiding the editor there would leave its empty Space behind.
        if exitFullScreen(then: { [weak self] in self?.showHistory() }) { return }
        rememberFrontmostApp()
        closeSettings()
        
        // Leave presentation first, so history takes the editor's normal frame, not the
        // enlarged one — and a hidden editor isn't left in presentation mode.
        endPresentation(animate: false)
        
        let anchor = visibleWindowFrame()
        // Back from editing one of its entries: return to the same list.
        if let hw = historyWindow, editorViewModel.buffer(scratch: false).sourceEntryID != nil {
            editorWindow?.orderOut(nil)
            NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            hw.makeKeyAndOrderFront(nil)
            if let anchor { place(hw, replacing: anchor) }
            return
        }
        
        // Otherwise start fresh — no leftover search or selection from last time.
        closeHistory()
        closeEditor()
        createHistoryWindow(replacing: anchor)
    }
    
    func createHistoryWindow(replacing anchor: NSRect? = nil) {
        let contentView = HistoryView(
            historyManager: historyManager,
            onSelectEntry: { [weak self] entry in
                self?.loadEntryToEditor(entry)
            },
            onPaste: { [weak self] entry in
                self?.pasteFromHistory(entry)
            },
            onClose: { [weak self] in
                self?.closeHistory()
                self?.returnFocusIfIdle()
            }
        )
        
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: savedSize(key: Self.historySizeKey, default: NSSize(width: 700, height: 500))),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        
        place(window, replacing: anchor)
        window.title = "History"
        window.backgroundColor = AppTheme.windowBG
        // Let the title bar show the background colour instead of the system's lighter one.
        window.titlebarAppearsTransparent = true
        window.identifier = NSUserInterfaceItemIdentifier("history")
        window.contentView = NSHostingView(rootView: contentView)
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 600, height: 400)
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        
        self.historyWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        
        // Focus the list so first entry is highlighted. Force layout so the SwiftUI List's
        // table exists now; fall back to the next run loop turn if it still doesn't.
        window.contentView?.layoutSubtreeIfNeeded()
        if let tableView = findTableView(in: window.contentView) {
            window.makeFirstResponder(tableView)
        } else {
            DispatchQueue.main.async {
                if let tableView = self.findTableView(in: window.contentView) {
                    window.makeFirstResponder(tableView)
                }
            }
        }
    }
    
    func findSubview<T: NSView>(ofType type: T.Type, in view: NSView?) -> T? {
        guard let view = view else { return nil }
        if let match = view as? T { return match }
        for subview in view.subviews {
            if let found = findSubview(ofType: type, in: subview) {
                return found
            }
        }
        return nil
    }
    
    func findTableView(in view: NSView?) -> NSTableView? {
        findSubview(ofType: NSTableView.self, in: view)
    }
    
    func findTextView(in view: NSView?) -> NSTextView? {
        findSubview(ofType: NSTextView.self, in: view)
    }
    
    func loadEntryToEditor(_ entry: HistoryEntry) {
        // Hide but don't destroy — closing the editor returns here
        let anchor = historyWindow?.frame
        historyWindow?.orderOut(nil)
        openEdit(entry.text, origin: .history, language: entry.language, sourceEntryID: entry.id, replacing: anchor)
    }
    
    /// ⌘↩ / ⌘1–9 in History: pastes the entry into the app the user came from.
    func pasteFromHistory(_ entry: HistoryEntry) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(entry.text, forType: .string)
        closeHistory()
        editorWindow?.orderOut(nil)
        pasteIntoPreviousApp()
    }
    
    func closeHistory() {
        if let window = historyWindow { rememberSize(of: window, key: Self.historySizeKey) }
        historyWindow?.close()
        historyWindow = nil
        historyKeyHandler = nil
        historyManager.forgetDeleted()
    }
    
    /// The editor shortcut: opens the editor on the selection in the frontmost app, or the
    /// clipboard, or brings back the unsaved edit when there's nothing new. Pressed while the
    /// edit is frontmost it hides; over the scratch pad it switches to the edit.
    /// From the menu bar it skips the simulated ⌘C.
    func showEditor(fromMenu: Bool = false) {
        let vm = editorViewModel
        let pasteboard = NSPasteboard.general
        if let window = editorWindow, window.isKeyWindow {
            if !vm.isScratch {
                // The menu item only ever opens; the hotkey toggles.
                if fromMenu { presentEditorWindow(replacing: window.frame) } else { dismissEditor() }
            } else if vm.buffer(scratch: false).text.isEmpty {
                openEdit(pasteboard.string(forType: .string) ?? "", origin: .clipboard, replacing: visibleWindowFrame())
            } else {
                resumeEdit(replacing: visibleWindowFrame())
            }
            return
        }
        // On screen but not key: behind another app while presenting, or behind one of Mangle's
        // own panels (the shortcuts popover). Just bring it forward, rather than replacing what's
        // there. (A window the When Clicking Away setting kept up behind another app picks up
        // the new selection, as a hidden one would.)
        if let window = editorWindow, window.isVisible,
           vm.isPresenting || NSWorkspace.shared.frontmostApplication == NSRunningApplication.current {
            presentEditorWindow(replacing: window.frame)
            return
        }
        
        let sourceApp = NSWorkspace.shared.frontmostApplication
        rememberFrontmostApp()
        let anchor = visibleWindowFrame()
        
        // History is frontmost: there's no selection to read, so use the clipboard —
        // or, mid-way through editing one of its entries, go back to that.
        if historyWindow?.isKeyWindow == true {
            if vm.buffer(scratch: false).sourceEntryID != nil {
                historyWindow?.orderOut(nil)
                resumeEdit(replacing: anchor)
            } else {
                closeHistory()
                openEdit(pasteboard.string(forType: .string) ?? "", origin: .clipboard, replacing: anchor)
            }
            return
        }
        closeHistory()
        
        let hasEdit = !vm.buffer(scratch: false).text.isEmpty
        let clipboardChanged = pasteboard.changeCount != clipboardChangeCountOnHide
        let selectionOrigin = EditorOrigin.selection(app: sourceApp == NSRunningApplication.current ? nil : sourceApp?.localizedName)
        
        // Try AX first — instant, no side effects
        if AXIsProcessTrusted(), let selected = selectedTextFromFrontmostApp(), !selected.isEmpty {
            openEdit(selected, origin: selectionOrigin, replacing: anchor)
            return
        }
        
        // Nothing new to read: bring back the unsaved edit unless something's been copied
        // since it was hidden.
        guard AXIsProcessTrusted(), !fromMenu else {
            if hasEdit, !clipboardChanged {
                resumeEdit(replacing: anchor)
            } else {
                openEdit(pasteboard.string(forType: .string) ?? "", origin: .clipboard, replacing: anchor)
            }
            return
        }
        
        // Simulate Cmd+C — this also catches selections in apps that don't expose AX text.
        // What the user had copied is put back afterwards, when it's plain text.
        let previousText = pasteboard.string(forType: .string) ?? ""
        let savedChangeCount = pasteboard.changeCount
        let savedItems = snapshotPasteboard()
        
        let src = CGEventSource(stateID: .hidSystemState)
        let cKey = KeyboardLayout.keyCode(for: "c", fallback: 0x08)
        let dn = CGEvent(keyboardEventSource: src, virtualKey: cKey, keyDown: true)
        dn?.flags = .maskCommand
        dn?.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        let up = CGEvent(keyboardEventSource: src, virtualKey: cKey, keyDown: false)
        up?.flags = .maskCommand
        up?.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        dn?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
        
        // Poll for the copy to land instead of always waiting the full timeout — most apps
        // write the pasteboard within a few ms, so the editor appears almost immediately.
        let deadline = Date().addingTimeInterval(0.15)
        func finish() {
            let newText = pasteboard.string(forType: .string) ?? ""
            let copied = pasteboard.changeCount != savedChangeCount
            let gotNewText = copied && !newText.isEmpty && newText != previousText
            if copied, !savedItems.isEmpty {
                pasteboard.clearContents()
                pasteboard.writeObjects(savedItems)
            }
            if gotNewText {
                openEdit(newText, origin: selectionOrigin, replacing: anchor)
            } else if hasEdit, !clipboardChanged {
                resumeEdit(replacing: anchor)
            } else {
                openEdit(previousText, origin: .clipboard, replacing: anchor)
            }
        }
        func poll() {
            // Some apps clear the pasteboard and write the text a moment later, so wait until
            // there's actually a string, not just a changeCount bump.
            let copied = pasteboard.changeCount != savedChangeCount && pasteboard.string(forType: .string) != nil
            if copied || Date() >= deadline {
                finish()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { poll() }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { poll() }
    }
    
    /// A copy of the pasteboard, so it can be put back after a simulated ⌘C — but only when
    /// it holds nothing but text. Apps like Excel and Photoshop render most of their formats
    /// only when asked, so reading those could stall the hotkey for seconds; then the copy
    /// is left in place instead (empty result).
    private func snapshotPasteboard() -> [NSPasteboardItem] {
        let items = NSPasteboard.general.pasteboardItems ?? []
        let allText = items.allSatisfy { item in
            item.types.allSatisfy { type in
                guard let utType = UTType(type.rawValue) else { return false }
                return utType.conforms(to: .text) || utType.conforms(to: .url)
            }
        }
        guard allText else { return [] }
        return items.map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }
    
    /// Reads the selected text from the currently frontmost app via the Accessibility API.
    /// Returns nil if permission hasn't been granted or nothing is selected.
    private func selectedTextFromFrontmostApp() -> String? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        // AX calls block until the target app answers; a hung app (common with Electron)
        // would otherwise stall the hotkey for the default ~6s timeout.
        AXUIElementSetMessagingTimeout(axApp, 0.25)
        var focusedEl: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedUIElementAttribute as CFString, &focusedEl) == .success,
              let el = focusedEl else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el as! AXUIElement, kAXSelectedTextAttribute as CFString, &value) == .success,
              let text = value as? String, !text.isEmpty else { return nil }
        return text
    }
    
    /// Shows the editor in place of `anchor` (the frame of a Mangle window that was on
    /// screen), or near the cursor when nothing was showing.
    private func presentEditorWindow(replacing anchor: NSRect? = nil) {
        closeSettings()
        
        if let window = editorWindow {
            NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            window.makeKeyAndOrderFront(nil)
            // Position after makeKeyAndOrderFront so our placement overrides any macOS window restoration
            if !editorViewModel.isPresenting { place(window, replacing: anchor) }
        } else {
            createEditorWindow(replacing: anchor)
        }
        focusEditorTextView()
    }
    
    /// Make the text view first responder right away so the first keystrokes aren't lost.
    /// On first creation the SwiftUI hierarchy may not be built yet, so force a layout pass.
    private func focusEditorTextView() {
        guard let window = editorWindow else { return }
        if editorViewModel.textView == nil { window.contentView?.layoutSubtreeIfNeeded() }
        if let textView = editorViewModel.textView ?? findTextView(in: window.contentView) {
            window.makeFirstResponder(textView)
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, let textView = self.editorViewModel.textView ?? self.findTextView(in: window.contentView) else { return }
                window.makeFirstResponder(textView)
            }
        }
    }
    
    func createEditorWindow(replacing anchor: NSRect? = nil) {
        let contentView = EditorView(viewModel: editorViewModel, onSave: { [weak self] in
            guard let self else { return }
            if let file = self.editorViewModel.openFile {
                self.save(to: file)
            } else if self.editorViewModel.isScratch {
                self.saveToNewFile()
            } else {
                self.saveToClipboard()
                self.returnFocusIfIdle()
            }
        }, onSaveAndPaste: { [weak self] in
            self?.saveAndPaste()
        }, onClose: { [weak self] in
            self?.dismissEditor()
        }, onDiscard: { [weak self] in
            self?.discardDocument()
        }, onNewScratch: { [weak self] in
            self?.newScratch()
        }, onTogglePresentation: { [weak self] in
            self?.togglePresentation()
        }, onTogglePresentationFullScreen: { [weak self] in
            self?.togglePresentationFullScreen()
        }, onArrangeWindow: { [weak self] arrangement in
            guard let self, let window = self.editorWindow else { return }
            self.arrange(window, arrangement)
        }, onShowHistory: { [weak self] in
            self?.showHistory()
        }, onShowSettings: { [weak self] in
            self?.showSettings()
        })
        
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: savedSize(key: Self.editorSizeKey, default: NSSize(width: 680, height: 480))),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        
        place(window, replacing: anchor)
        window.identifier = NSUserInterfaceItemIdentifier("editor")
        window.backgroundColor = AppTheme.windowBG
        // Let the title bar show the background colour instead of the system's lighter one.
        window.titlebarAppearsTransparent = true
        window.contentView = NSHostingView(rootView: contentView)
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        // Full-screen auxiliary so it opens over a full-screen app instead of switching Spaces.
        window.collectionBehavior = Self.editorCollectionBehavior
        window.delegate = self
        titleObserver = editorViewModel.$isScratch.combineLatest(editorViewModel.$origin, editorViewModel.$scratchFile)
            .sink { [weak window] isScratch, origin, scratchFile in
                // Always "Mangle", with where the text came from underneath.
                window?.title = "Mangle"
                if isScratch {
                    window?.subtitle = scratchFile.map { "Scratch Pad — \($0.name)" } ?? "Scratch Pad"
                } else {
                    window?.subtitle = origin.title
                }
            }
        
        self.editorWindow = window
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        window.makeKeyAndOrderFront(nil)
    }
    
    /// Copies, closes, then switches back to the app the text came from and pastes it there.
    func saveAndPaste() {
        // Paste only once the editor is out of full screen and hidden, or ⌘V lands mid-transition.
        if exitFullScreen(then: { [weak self] in self?.saveAndPaste() }) { return }
        // A file opened from Finder would paste back into Finder, where ⌘V does nothing useful
        // (or lands in a rename field), so it only copies.
        if !editorViewModel.isScratch, editorViewModel.origin.isFile,
           previousApp?.bundleIdentifier == "com.apple.finder" {
            saveToClipboard()
            returnFocusIfIdle()
            return
        }
        saveToClipboard(toast: nil)
        pasteIntoPreviousApp()
    }
    
    /// Switches back to the app the user came from and pastes the clipboard there.
    private func pasteIntoPreviousApp() {
        guard let target = previousApp, !target.isTerminated else {
            showToast("Copied to clipboard")
            return
        }
        guard AXIsProcessTrusted() else {
            showToast("Copied — enable Accessibility to paste automatically")
            target.activate()
            return
        }
        target.activate()
        // Wait for the target to actually become frontmost before sending ⌘V, or the
        // keystroke can land in the wrong app.
        let deadline = Date().addingTimeInterval(1.0)
        func attempt() {
            if NSWorkspace.shared.frontmostApplication == target {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    let src = CGEventSource(stateID: .hidSystemState)
                    let vKey = KeyboardLayout.keyCode(for: "v", fallback: 0x09)
                    let down = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: true)
                    down?.flags = .maskCommand
                    let up = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: false)
                    up?.flags = .maskCommand
                    down?.post(tap: .cghidEventTap)
                    up?.post(tap: .cghidEventTap)
                    self?.showToast("Pasted")
                }
            } else if Date() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { attempt() }
            } else {
                showToast("Copied to clipboard")
            }
        }
        attempt()
    }
    
    /// ⌘S on a document opened from a file: writes it back and leaves the editor open, as
    /// other editors do. Asks first if the file changed on disk since Mangle last read or wrote it.
    private func save(to file: TextFile, overwritingChanges: Bool = false) {
        let onDisk = OpenedFile.modificationDate(of: file.url)
        if !overwritingChanges, onDisk != file.modified {
            if onDisk != nil, !editorViewModel.isDirty {
                confirmReload(file)
            } else {
                confirmOverwrite(file, missing: onDisk == nil)
            }
            return
        }
        let vm = editorViewModel
        // Rewriting an unchanged file would only bump its date, and other editors with it open
        // would report it changed.
        if !vm.isDirty, onDisk != nil, onDisk == file.modified {
            showToast("No changes to save")
            return
        }
        let text = vm.text
        let (data, encoding) = OpenedFile.encode(text, as: file.encoding)
        do {
            try OpenedFile.write(data, to: file.url)
        } catch {
            showToast("Couldn't save \(file.name)")
            return
        }
        var saved = file
        saved.encoding = encoding
        saved.modified = OpenedFile.modificationDate(of: file.url)
        // Saves go into history like ⌘S to the clipboard does, one entry per document that
        // later saves update, so what isn't dirty is always in history (⌘N relies on that).
        if !SettingsManager.shared.pauseHistory {
            saved.historyEntryID = historyManager.addEntry(text, isScratch: vm.isScratch, replacing: file.historyEntryID)
        }
        vm.link(to: saved)
        vm.markSaved()
        saveDraft()
        showToast(encoding == file.encoding ? "Saved \(file.name)" : "Saved \(file.name) as UTF-8")
    }

    /// Asks where to save the document on screen, then ties it to that file so later ⌘S
    /// presses save there: ⌘S on a scratch pad with no file yet, or Save As when the file
    /// went missing.
    /// `previous` is the missing file for Save As: its name, encoding and History entry carry over.
    private func saveToNewFile(previous: TextFile? = nil) {
        guard let window = editorWindow else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = previous?.name
            ?? "Untitled.\(OpenIn.fileExtension(for: editorViewModel.currentLanguage))"
        // The sheet hides with the window, so by the time it's answered the document may
        // have been replaced (the hotkey, another Open With); its text mustn't go to this file.
        let scratch = editorViewModel.isScratch
        let generation = editorViewModel.generation(scratch: scratch)
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            guard self.editorViewModel.generation(scratch: scratch) == generation else {
                self.showToast("Not saved: that document was replaced")
                return
            }
            guard self.editorViewModel.isScratch == scratch else {
                self.showToast("Not saved: switch back to the \(scratch ? "scratch pad" : "edit") and save again")
                return
            }
            // The panel already asked about replacing an existing file.
            let file = TextFile(url: url, encoding: previous?.encoding ?? .utf8, modified: nil,
                                historyEntryID: previous?.historyEntryID)
            self.save(to: file, overwritingChanges: true)
        }
    }

    /// The file changed on disk but hasn't been edited here: offer the newer copy instead of
    /// writing the older text over it.
    private func confirmReload(_ file: TextFile) {
        guard let window = editorWindow else { return }
        let alert = NSAlert()
        alert.messageText = "\(file.name) has changed on disk."
        alert.informativeText = "You haven't edited it here. Load the newer version?"
        alert.addButton(withTitle: "Reload")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self,
                  self.editorViewModel.openFile?.url == file.url, !self.editorViewModel.isDirty else { return }
            do {
                let (text, read) = try OpenedFile.read(file.url)
                var fresh = read
                fresh.historyEntryID = file.historyEntryID
                self.editorViewModel.reload(text, from: fresh)
                self.showToast("Reloaded \(file.name)")
            } catch OpenedFile.ReadError.tooLarge {
                self.showToast("\(file.name) is now too large to open")
            } catch OpenedFile.ReadError.notText {
                self.showToast("\(file.name) is no longer a text file")
            } catch {
                self.showToast("Couldn't read \(file.name)")
            }
        }
    }

    /// The file changed on disk: overwrite it or not. If it's gone (moved or deleted), the
    /// sandbox's access went with it, so the only offer is to copy the text.
    private func confirmOverwrite(_ file: TextFile, missing: Bool) {
        guard let window = editorWindow else { return }
        let alert = NSAlert()
        if missing {
            alert.messageText = "\(file.name) has been moved or deleted."
            alert.informativeText = "Mangle can't save to it any more. Your text is still here."
            alert.addButton(withTitle: "Save As…")
            alert.addButton(withTitle: "Copy to Clipboard")
        } else {
            alert.messageText = "\(file.name) has changed on disk."
            alert.informativeText = "Something else edited it since Mangle opened it. Replace those changes with your version?"
            alert.addButton(withTitle: "Overwrite")
        }
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, self.editorViewModel.openFile?.url == file.url else { return }
            switch (response, missing) {
            case (.alertFirstButtonReturn, false):
                self.save(to: file, overwritingChanges: true)
            case (.alertFirstButtonReturn, true):
                // The alert sheet is still closing; the save panel can't open over it.
                DispatchQueue.main.async { self.saveToNewFile(previous: file) }
            case (.alertSecondButtonReturn, true):
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(self.editorViewModel.text, forType: .string)
                self.showToast("Copied to clipboard")
            default:
                break
            }
        }
    }

    func saveToClipboard(toast: String? = "Copied to clipboard") {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(editorViewModel.text, forType: .string)
        
        // Persist manually-set language back to the source history entry
        if let sourceID = editorViewModel.sourceEntryID, editorViewModel.languageIsManual {
            historyManager.updateLanguage(for: sourceID, language: editorViewModel.currentLanguage)
        }
        
        // Save to history (unless paused). Saving an edit of a history entry updates it.
        if !SettingsManager.shared.pauseHistory {
            historyManager.addEntry(editorViewModel.text, isScratch: editorViewModel.isScratch,
                                    replacing: editorViewModel.sourceEntryID)
        }
        
        editorViewModel.sourceEntryID = nil
        // Copying a file's text doesn't save the file, so it stays unsaved.
        if editorViewModel.openFile == nil { editorViewModel.markSaved() }
        closeHistory()
        closeEditor()
        saveDraft()
        if let toast { showToast(toast) }
    }
    
    private func screenAtCursor() -> NSScreen {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
    }
    
    private func centerWindow(_ window: NSWindow, on screen: NSScreen) {
        let sf = screen.visibleFrame
        let wf = window.frame
        window.setFrameOrigin(NSPoint(x: sf.midX - wf.width / 2, y: sf.midY - wf.height / 2))
    }
    
    /// The frame of whichever editor/history window is on screen, so the next one can open
    /// in its place instead of jumping to the cursor.
    private func visibleWindowFrame() -> NSRect? {
        [editorWindow, historyWindow].compactMap { $0 }.first { $0.isVisible }?.frame
    }
    
    /// Puts `window` where `anchor` was (top-left corners aligned, since the windows differ
    /// in size), or where the Windows Open setting says when there's no anchor.
    private func place(_ window: NSWindow, replacing anchor: NSRect?) {
        guard let anchor else {
            switch SettingsManager.shared.windowPlacement {
            case .cursor: positionWindowNearCursor(window)
            case .center: centerWindow(window, on: screenAtCursor())
            case .lastPosition: if !positionWindowAtLastPosition(window) { positionWindowNearCursor(window) }
            }
            return
        }
        guard anchor != window.frame else { return }
        window.setFrameTopLeftPoint(NSPoint(x: anchor.minX, y: anchor.maxY))
    }
    
    private func positionWindowNearCursor(_ window: NSWindow) {
        let screen = screenAtCursor()
        let cursor = NSEvent.mouseLocation
        // Keep clear of the screen edges (and the menu bar and Dock) rather than opening flush
        // against them. A window too big for the inset area still keeps its top-left on screen.
        let margin: CGFloat = 32
        let sf = screen.visibleFrame.insetBy(dx: margin, dy: margin)
        let wf = window.frame
        let x = max(sf.minX, min(cursor.x - wf.width / 2,  sf.maxX - wf.width))
        let y = min(sf.maxY - wf.height, max(sf.minY, cursor.y - wf.height / 2))
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }
    
    /// Returns false when there's no saved position, or its display is no longer connected.
    private func positionWindowAtLastPosition(_ window: NSWindow) -> Bool {
        guard let string = UserDefaults.standard.string(forKey: Self.windowPositionKey) else { return false }
        let topLeft = NSPointFromString(string)
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(topLeft, $0.frame, false) }) else { return false }
        // The other window may be bigger, or the display smaller now; keep it on screen,
        // top-left first.
        let sf = screen.visibleFrame
        let wf = window.frame
        let x = max(sf.minX, min(topLeft.x, sf.maxX - wf.width))
        let y = min(sf.maxY, max(topLeft.y, sf.minY + wf.height))
        window.setFrameTopLeftPoint(NSPoint(x: x, y: y))
        return true
    }
    
    /// The toast on screen, so a new one replaces it rather than stacking on top.
    private var toastPanel: NSPanel?
    
    func showToast(_ message: String) {
        // Always defer to next run loop so we never trigger NSPanel constraint
        // loops when called from inside a SwiftUI layout pass or button action.
        DispatchQueue.main.async { self._showToast(message) }
    }
    
    private func _showToast(_ message: String) {
        let screen = screenAtCursor()
        
        // Pure AppKit toast — avoids NSHostingView constraint loops in borderless panels.
        let hPad: CGFloat = 12
        let iconSize: CGFloat = 16
        let spacing: CGFloat = 8
        let height: CGFloat = 34
        
        // Size the label from the field itself — measuring the bare string ignores the
        // cell's padding and clips the last character.
        let label = NSTextField(labelWithString: message)
        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = .labelColor
        label.lineBreakMode = .byClipping
        let labelSize = label.fittingSize
        let width = hPad + iconSize + spacing + ceil(labelSize.width) + hPad
        
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        let container = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.material = .popover
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 9
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 0.5
        container.layer?.borderColor = NSColor.separatorColor.cgColor

        // The popover material reads a bit light in dark mode; dim it slightly.
        if container.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            let dim = NSView(frame: container.bounds)
            dim.wantsLayer = true
            dim.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.25).cgColor
            container.addSubview(dim)
        }
        
        let icon = NSImageView(frame: NSRect(x: hPad, y: (height - iconSize) / 2, width: iconSize, height: iconSize))
        if let logo = NSImage(named: "MenuBarIcon")?.copy() as? NSImage {
            logo.isTemplate = true
            icon.image = logo
        }
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.contentTintColor = AppTheme.teal
        container.addSubview(icon)
        
        label.frame = NSRect(
            x: hPad + iconSize + spacing,
            y: (height - labelSize.height) / 2,
            width: ceil(labelSize.width),
            height: labelSize.height
        )
        container.addSubview(label)
        
        panel.contentView = container
        // The shadow is computed from the window's opaque pixels; refresh once content is in.
        panel.invalidateShadow()
        
        // Top-right of the editor/history window while one is showing (below its title
        // bar); top-right of the screen otherwise, e.g. after Save has closed the editor.
        let x: CGFloat
        let y: CGFloat
        if let window = [editorWindow, historyWindow].compactMap({ $0 }).first(where: { $0.isVisible }) {
            let margin: CGFloat = 12
            let contentTop = window.frame.minY + window.contentLayoutRect.maxY
            x = window.frame.maxX - width - margin
            y = contentTop - height - margin
        } else {
            let margin: CGFloat = 16
            x = screen.visibleFrame.maxX - width  - margin
            y = screen.visibleFrame.maxY - height - margin
        }
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        
        // A toast already up gives way at once, so quick repeats (held keys, back-to-back
        // actions) show the latest message instead of a pile of overlapping ones.
        let replacing = toastPanel != nil
        toastPanel?.close()
        toastPanel = panel
        panel.alphaValue = replacing ? 1 : 0
        panel.orderFront(nil)
        
        if !replacing {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                panel.animator().alphaValue = 1
            }
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self, weak panel] in
            guard let panel, panel === self?.toastPanel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.3
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                panel.close()
                if self?.toastPanel === panel { self?.toastPanel = nil }
            })
        }
    }
    
    func closeEditor() {
        // Hiding a full-screen window would leave its empty Space behind.
        if exitFullScreen(then: { [weak self] in
            self?.closeEditor()
            self?.returnFocusIfIdle()
        }) { return }
        endPresentation(animate: false)
        let anchor = editorWindow?.isVisible == true ? editorWindow?.frame : nil
        editorWindow?.orderOut(nil)
        // Cancelling an edit ends the history→editor context, so clear the source reference.
        // This ensures the next editor open is treated as fresh (cursor-positioned) rather
        // than a restore, even if historyWindow is still alive but hidden.
        editorViewModel.sourceEntryID = nil
        if let hw = historyWindow {
            NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            hw.makeKeyAndOrderFront(nil)
            // Back to history in the editor's place, in case the editor was moved.
            if let anchor { place(hw, replacing: anchor) }
        }
    }
    
    func closeSettings() {
        settingsWindow?.close()
    }
    
    // MARK: - Window delegate
    
    /// The close button hides, the same as Esc, rather than closing.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === editorWindow {
            if let requestClose = editorViewModel.requestClose { requestClose() } else { dismissEditor() }
            return false
        }
        if sender === historyWindow {
            closeHistory()
            returnFocusIfIdle()
            return false
        }
        return true
    }
    
    func windowDidEndLiveResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === editorWindow { rememberSize(of: window, key: Self.editorSizeKey) }
        if window === historyWindow { rememberSize(of: window, key: Self.historySizeKey) }
        // Resizing from the top edge moves the top-left without moving the origin.
        rememberPosition(of: window)
    }
    
    func windowDidMove(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        rememberPosition(of: window)
    }
    
    /// For the Last Position setting. Recorded whatever the setting, so switching to it
    /// picks up where the windows were.
    private func rememberPosition(of window: NSWindow) {
        guard window === editorWindow || window === historyWindow, window.isVisible,
              !(window === editorWindow && editorViewModel.isPresenting) else { return }
        UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: window.frame.minX, y: window.frame.maxY)),
                                  forKey: Self.windowPositionKey)
    }
    
    /// Window sizes are kept across launches; positions are kept by `windowDidMove`.
    private func rememberSize(of window: NSWindow?, key: String) {
        guard let window else { return }
        if window === editorWindow, editorViewModel.isPresenting { return }
        UserDefaults.standard.set(NSStringFromSize(window.frame.size), forKey: key)
    }
    
    private func savedSize(key: String, default size: NSSize) -> NSSize {
        guard let string = UserDefaults.standard.string(forKey: key) else { return size }
        let saved = NSSizeFromString(string)
        return saved.width >= 400 && saved.height >= 300 ? saved : size
    }
}

// Helper extension for FourCharCode
extension String {
    var fourCharCodeValue: FourCharCode {
        var result: FourCharCode = 0
        for char in self.utf8 {
            result = (result << 8) + FourCharCode(char)
        }
        return result
    }
}
