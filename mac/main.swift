import AppKit
import ServiceManagement

let sample = """
price = €120
20% off price
$250 in EUR
2 hours 45 min in minutes
today + 14 days
mortgage $300k at 6% for 30 years

"""
let examples = [
    ("По-русски", ["(1 500 000 руб под 12% на 1 год) - 1 500 000 - 13%", "вклад 10 000 евро под 5% на 3 года", "кредит 50 000 евро под 2,5% на 5 лет ежемесячно", "ипотека 3 млн рублей под 8% на 15 лет итого", "500 юсд - 20% в рубли", "20 процентов от 150", "сегодня + 2 недели", "2 часа 45 минут в минутах", "5 миль в км", "цена = 1000 руб\nцена со скидкой 15%"]),
    ("Math", ["(48 + 12) × 3", "sqrt(144) + 2^3", "25% of 360", "€85 - 15%", "45 is what % of 180"]),
    ("Notebook", ["budget = €1500\nbudget - 25%", "Coffee: €4\nLunch: €15\nsum", "10\n20\n30\naverage", "125 + 20%\nans / 3"]),
    ("Currencies", ["500 USD - 20% in rub", "$250 in EUR", "100 GBP to JPY", "€50 + $35", "20% off £80 in USD"]),
    ("Units", ["5 miles in km", "72 °F to °C", "10 kg to lb", "2 GiB to MiB", "5 ft 8 inches in cm"]),
    ("Dates & time", ["today + 2 weeks", "days until 2030-01-01", "Feb 28 2028 + 1 day", "9am until 5:30pm", "now + 45 min", "2h 30min to minutes"]),
    ("Loans & savings", ["10 000 eur 5% for 3 years", "car credit 50 000 EUR at 2,5% for 5 years monthly", "car credit 50 000 EUR at 2,5% for 5 years total", "mortgage $300k at 6% for 30 years monthly", "loan €15k at 5% for 48 months", "cost €15k at 5% for 48 months", "interest $2k at 4% for 1 year", "savings €10k at 5% for 10 years"])
]
final class Panel: NSPanel {
    private static let key = "panelSize.v1"
    static let minimum = NSSize(width: 380, height: 165)
    static var preferred: NSSize {
        let saved = NSSizeFromString(UserDefaults.standard.string(forKey: key) ?? "")
        guard saved.width >= minimum.width, saved.height >= minimum.height,
              saved.width.isFinite, saved.height.isFinite else {return NSSize(width: 536, height: 324)}
        return saved
    }
    func rememberSize() {
        let size = frame.size
        guard size != Self.preferred else {return}
        UserDefaults.standard.set(NSStringFromSize(size), forKey: Self.key)
    }
    weak var notebook: Notebook?
    override func sendEvent(_ event: NSEvent) {
        // AppKit can direct clicks outside the text container to its clip view.
        if event.type == .leftMouseDown, attachedSheet == nil,
           notebook?.copyIfResult(at: event.locationInWindow) == true {
            if let notebook { makeFirstResponder(notebook) }
            return
        }
        super.sendEvent(event)
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
final class Surface: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if point.y >= bounds.maxY - 41 {
            window?.performDrag(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }
    // A solid layer color needs no full-window bitmap on Retina displays.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = paper.cgColor }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

// The borderless panel has no system title bar. Fade the notebook into
// its controls with a small AppKit gradient above both text and results.
private final class NotebookEdge: NSView {
    func follow(_ clip: NSClipView) {
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled(_:)),
            name: NSView.boundsDidChangeNotification, object: clip)
        update(clip)
    }

    @objc private func scrolled(_ note: Notification) {
        if let clip = note.object as? NSClipView { update(clip) }
    }

    private func update(_ clip: NSClipView) {
        let opacity = min(1, max(0, clip.bounds.minY / 8))
        if alphaValue != opacity { alphaValue = opacity }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let colors = [1.0, 0.84, 0.45, 0.12, 0.0].map { paper.withAlphaComponent($0) }
        NSGradient(colors: colors)?.draw(in: bounds, angle: -90)
    }
}

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate, NSTextFieldDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var detachedContent: NSView?
    private var detachTimer: Timer?
    private var panel: Panel?
    private var editor: Notebook!
    private var pin: NSButton!
    private var picker: NSButton!
    private var titleField: NSTextField!
    private var titleWidth: CGFloat = 0
    private var scroll: NSScrollView!
    private var positioned = false
    private lazy var books = Books()
    private var dot: NSView!
    private lazy var rates = Rates()
    private lazy var updater: Updater = {
        let updater = Updater()
        updater.changed = { [weak self] in self?.updateDot() }
        updater.canRestart = { [weak self] in
            guard let self else { return false }
            return self.panel?.isVisible != true && !self.showingMenu && self.panel?.attachedSheet == nil
        }
        updater.prepare = { [weak self] in
            self?.hide()
            UserDefaults.standard.synchronize()
        }
        return updater
    }()
    private var saveTimer: Timer?
    private var changed = false
    private var pinned = false
    private var monitor: Any?
    private var width: CGFloat { panel!.frame.width }
    private var height: CGFloat { panel!.frame.height }
    private var showingMenu = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = item.button else {return}
        button.image = statusIcon()
        button.toolTip = "Sumlet"
        button.target = self
        button.action = #selector(toggle)
        button.sendAction(on: [.leftMouseUp,.rightMouseUp])
        #if QA
        verify()
        #endif
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { show() }
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        finishTitle()
        panel?.rememberSize()
        save()
    }

    func windowDidResize(_ notification: Notification) {
        guard let editor, let scroll else {return}
        editor.fitViewport(scroll.contentSize)
        layoutTitle(editing: titleField.currentEditor() != nil)
    }
    func windowDidEndLiveResize(_ notification: Notification) {
        panel?.rememberSize()
    }

    @objc func toggle() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            menu(at: item.button!)
        } else if panel?.isVisible == true { hide() } else { show() }
    }
    func show() {
        guard !updater.restarting else { return }
        let firstOpen = panel == nil
        if firstOpen { build() }
        guard let panel, let anchor = item.button?.window else { return }
        detachTimer?.invalidate()
        detachTimer = nil
        if let detachedContent {
            panel.contentView = detachedContent
            self.detachedContent = nil
        }
        let screen = anchor.screen ?? NSScreen.main!
        let bounds = screen.visibleFrame.insetBy(dx: 7, dy: 5)
        if !positioned || !NSScreen.screens.contains(where: { $0.visibleFrame.contains(panel.frame) }) {
            var frame = panel.frame
            frame.size.width = min(frame.width, bounds.width)
            frame.size.height = min(frame.height, bounds.height)
            let x = min(max(anchor.frame.midX-frame.width/2, bounds.minX), bounds.maxX-frame.width)
            frame.origin = NSPoint(x: round(x), y: max(bounds.minY, min(bounds.maxY, anchor.frame.minY-5)-frame.height))
            panel.setFrame(frame, display: false)
            positioned = true
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(editor)
        item.button?.highlight(true)
        if !firstOpen { refresh() }
        updater.onOpen()
        rates.update()
        if monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown,.rightMouseDown]) { [weak self] _ in
                guard let self, !self.pinned, !self.showingMenu, self.panel?.attachedSheet == nil else { return }
                self.hide()
            }
        }
    }
    @objc func hide() {
        finishTitle()
        panel?.rememberSize()
        panel?.orderOut(nil)
        item.button?.highlight(false)
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        save()
        updater.onHide()
        // A hidden window can retain several Retina drawing buffers. Keep the
        // text view and its undo history, but detach it after quick toggles.
        guard detachTimer == nil, detachedContent == nil, panel != nil else { return }
        detachTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.detachTimer = nil
            guard let panel = self.panel, !panel.isVisible, panel.attachedSheet == nil else { return }
            self.detachedContent = panel.contentView
            panel.contentView = nil
        }
    }
    func applicationDidResignActive(_ notification: Notification) {
        if !pinned && !showingMenu && panel?.attachedSheet == nil && panel?.isVisible == true { hide() }
    }
    private func toolbarButton(_ symbol: String, _ tip: String, _ action: Selector, x: CGFloat) -> NSButton {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: self, action: action)
        b.frame = NSRect(x: x, y: height-38, width: 32, height: 30)
        b.autoresizingMask = [.minXMargin, .minYMargin]
        b.isBordered = false
        b.bezelStyle = .accessoryBarAction
        b.contentTintColor = .secondaryLabelColor
        b.toolTip = tip
        panel?.contentView?.addSubview(b)
        return b
    }
    private func build() {
        let available = (item.button?.window?.screen ?? NSScreen.main!).visibleFrame.insetBy(dx: 7, dy: 5)
        let size = Panel.preferred
        let rect = NSRect(x: 0, y: 0, width: min(size.width, available.width), height: min(size.height,available.height))
        let window = Panel(contentRect: rect, styleMask: [.borderless,.resizable], backing: .buffered, defer: false)
        window.minSize = Panel.minimum
        window.isMovable = true
        window.title = "Sumlet"
        // The notebook palette is sRGB. Avoid half-float backing stores on wide-gamut screens.
        window.colorSpace = .sRGB
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        window.delegate = self
        panel = window
        let root = Surface(frame: rect)
        root.wantsLayer = true
        root.layer?.cornerRadius = 17
        root.layer?.cornerCurve = .continuous
        root.layer?.masksToBounds = true
        root.layer?.borderWidth = 0.5
        root.layer?.borderColor = NSColor.gray.withAlphaComponent(0.3).cgColor
        window.contentView = root
        titleField = NSTextField()
        titleField.isBordered = false
        titleField.drawsBackground = false
        titleField.focusRingType = .none
        titleField.isEditable = true
        titleField.usesSingleLineMode = true
        titleField.lineBreakMode = .byTruncatingTail
        titleField.font = .systemFont(ofSize: 13, weight: .medium)
        titleField.textColor = .labelColor
        titleField.delegate = self
        titleField.toolTip = "Click to rename"
        titleField.setAccessibilityLabel("Notebook name")
        root.addSubview(titleField)
        picker = NSButton(image: NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Switch notebook")!
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))!, target: self, action: #selector(bookMenu(_:)))
        picker.isBordered = false
        picker.contentTintColor = .secondaryLabelColor
        picker.toolTip = "Switch notebook"
        root.addSubview(picker)
        pin = toolbarButton("pin", "Keep open", #selector(togglePin), x: width-79)
        _ = toolbarButton("ellipsis", "More", #selector(menu(at:)), x: width-45)
        scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: height-41))
        scroll.autoresizingMask = [.width,.height]
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        editor = Notebook(frame: NSRect(origin: .zero, size: scroll.contentSize))
        editor.configure()
        window.notebook = editor
        scroll.documentView = editor
        root.addSubview(scroll)
        let edge = NotebookEdge(frame: NSRect(x: 0, y: scroll.frame.maxY-20, width: width, height: 20))
        edge.autoresizingMask = [.width, .minYMargin]
        edge.follow(scroll.contentView)
        root.addSubview(edge)
        editor.delegate = self
        editor.close = { [weak self] in self?.hide() }
        dot = NSView(frame: NSRect(x: width-21, y: height-16, width: 6, height: 6))
        dot.autoresizingMask = [.minXMargin,.minYMargin]
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3
        dot.layer?.backgroundColor = NSColor.systemRed.cgColor
        dot.toolTip = "Rate update failed. Open More to retry."
        dot.isHidden = true
        root.addSubview(dot)
        rates.changed = { [weak self] in self?.refresh() }
        loadBook()
        setupShortcuts()
    }
    private func updateDot() {
        guard let dot else { return }
        dot.isHidden = !rates.offline && updater.available == nil
        dot.layer?.backgroundColor = (rates.offline ? NSColor.systemRed : .systemBlue).cgColor
        dot.toolTip = rates.offline ? "Rate update failed. Open More to retry." : "Sumlet update available"
    }
    private func refresh() {
        updateDot()
        if panel?.isVisible == true { editor.update(rates.quote, recolor: false) }
    }
    @objc func reloadRates() { rates.update(force: true) }
    @objc func togglePin() {
        pinned.toggle()
        pin.image = NSImage(systemSymbolName: pinned ? "pin.fill" : "pin", accessibilityDescription: pinned ? "Unpin" : "Keep open")
        pin.contentTintColor = pinned ? accent : .secondaryLabelColor
        pin.toolTip = pinned ? "Unpin" : "Keep open"
    }
    func textDidChange(_ notification: Notification) {
        editor.update(rates.quote, recolor: true)
        rates.update()
        changed = true
        // Move one deadline instead of queuing a work item for every keystroke.
        if let saveTimer {
            saveTimer.fireDate = Date(timeIntervalSinceNow: 0.6)
        } else {
            saveTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
                self?.save()
            }
        }
    }
    func textViewDidChangeSelection(_ notification: Notification) {
        editor.needsDisplay = true
    }
    private func save() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard changed else {return}
        books.text = editor.string
        changed = false
    }
    private func setupShortcuts() {
        let bar = NSMenu()
        let edit = NSMenu()
        let parent = bar.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
        parent.submenu = edit
        for (title,action,key) in [("Undo","undo:","z"),("Redo","redo:","Z"),("Cut","cut:","x"),
            ("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        edit.addItem(withTitle: "New Notebook", action: #selector(newBook), keyEquivalent: "n").target = self
        edit.addItem(withTitle: "Copy Result", action: #selector(copyResult), keyEquivalent: "\r").target = self
        edit.addItem(withTitle: "Close", action: #selector(hide), keyEquivalent: "w").target = self
        edit.addItem(withTitle: "Quit Sumlet", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
        NSApp.mainMenu = bar
    }
    @objc func copyResult(){ editor.copyAnswer() }
    @objc func clear() {
        editor.breakUndoCoalescing()
        editor.insertText("", replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
    }
    private func layoutTitle(editing: Bool = false) {
        let limit = width - 135
        let w = editing ? limit : min(limit, max(32,titleWidth))
        titleField.frame = NSRect(x: 17, y: height-32, width: w, height: 18)
        picker.frame = NSRect(x: titleField.frame.maxX, y: height-37, width: 25, height: 28)
    }
    private func updatePicker() {
        if titleField.stringValue != books.title {titleField.stringValue = books.title}
        let extent = (books.title as NSString).size(withAttributes: [.font: titleField.font!])
        titleWidth = ceil(extent.width) + 7
        layoutTitle()
        picker.setAccessibilityLabel("Switch notebook, " + books.title)
    }
    private func finishTitle() {
        if titleField?.currentEditor() != nil { panel?.makeFirstResponder(editor) }
    }
    func controlTextDidBeginEditing(_ notification: Notification) { layoutTitle(editing: true) }
    func controlTextDidEndEditing(_ notification: Notification) {
        books.rename(titleField.stringValue)
        updatePicker()
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            textView.string = books.title
        } else if selector != #selector(NSResponder.insertNewline(_:)) {return false}
        finishTitle()
        return true
    }
    private func loadBook() {
        saveTimer?.invalidate()
        saveTimer = nil
        changed = false
        editor.breakUndoCoalescing()
        editor.undoManager?.removeAllActions()
        editor.string = books.text
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        editor.update(rates.quote, recolor: true)
        updateDot()
        editor.scrollRangeToVisible(editor.selectedRange())
        updatePicker()
        panel?.makeFirstResponder(editor)
    }
    @objc func newBook() {
        finishTitle()
        save()
        books.add()
        loadBook()
    }
    @objc func chooseBook(_ sender: NSMenuItem) {
        finishTitle()
        guard sender.tag != books.current else {return}
        save()
        books.select(sender.tag)
        loadBook()
    }
    @objc func bookMenu(_ sender: NSButton) {
        finishTitle()
        let menu = NSMenu()
        for (index, name) in books.names.enumerated() {
            let item = menu.addItem(withTitle: name, action: #selector(chooseBook(_:)), keyEquivalent: "")
            item.tag = index
            item.target = self
            item.state = index == books.current ? .on : .off
        }
        present(menu, sender)
    }
    @objc func deleteBook() {
        guard let panel else {return}
        let alert = NSAlert()
        alert.messageText = "Delete “\(books.title)”?"
        alert.informativeText = "This permanently removes the notebook and its calculations."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self, response == .alertSecondButtonReturn else {return}
            self.books.deleteCurrent()
            self.loadBook()
        }
    }
    @objc func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems(); return }
            let alert = NSAlert(error: error)
            alert.messageText = "Couldn’t change Launch at Login"
            alert.runModal()
        }
    }
    @objc func menu(at sender: NSButton) {
        guard !updater.restarting else { return }
        let menu = NSMenu()
        if panel?.isVisible == true {
            finishTitle()
            menu.addItem(withTitle: "New Notebook", action: #selector(newBook), keyEquivalent: "n").target = self
            menu.addItem(withTitle: "Delete Notebook…", action: #selector(deleteBook), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Copy Result", action: #selector(copyResult), keyEquivalent: "\r").target = self
            menu.addItem(withTitle: "Clear Notebook", action: #selector(clear), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Examples", action: nil, keyEquivalent: "").submenu = exampleMenu()
            menu.addItem(.separator())
            let status = rates.offline ? "Rate update failed" : (rates.busy ? "Updating rates…" : "Refresh Rates")
            let reload = menu.addItem(withTitle: status, action: #selector(reloadRates), keyEquivalent: "")
            reload.target = self
            menu.addItem(withTitle: rates.dates, action: nil, keyEquivalent: "")
            menu.addItem(.separator())
        } else {
            menu.addItem(withTitle: "Show Sumlet", action: #selector(toggle), keyEquivalent: "").target = self
        }
        updater.addItems(to: menu)
        let status = SMAppService.mainApp.status
        let login = menu.addItem(withTitle: status == .requiresApproval ? "Approve Launch at Login…" : "Launch at Login",
                                 action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = status == .enabled ? .on : (status == .requiresApproval ? .mixed : .off)
        menu.addItem(withTitle: "Quit Sumlet", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
        present(menu, sender)
    }
    private func present(_ menu: NSMenu, _ sender: NSButton) {
        showingMenu = true
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY), in: sender)
        showingMenu = false
    }
    private func exampleMenu() -> NSMenu {
        let menu = NSMenu()
        for (category,lines) in examples {
            let group = menu.addItem(withTitle: category, action: nil, keyEquivalent: "")
            let sub = NSMenu()
            group.submenu = sub
            for line in lines {
                let item = sub.addItem(withTitle: line.replacingOccurrences(of: "\n", with: "  ·  "), action: #selector(insertExample(_:)), keyEquivalent: "")
                item.representedObject = line
                item.target = self
            }
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Click a result to copy it", action: nil, keyEquivalent: "")
        return menu
    }
    @objc func insertExample(_ sender: NSMenuItem) {
        guard let example = sender.representedObject as? String else {return}
        let note = editor.string
        let gap = note.isEmpty || note.hasSuffix("\n\n") ? "" : (note.hasSuffix("\n") ? "\n" : "\n\n")
        editor.insertText(gap + example + "\n", replacementRange: NSRange(location: note.utf16.count, length: 0))
        editor.scrollRangeToVisible(editor.selectedRange())
        panel?.makeFirstResponder(editor)
    }
}
let app = NSApplication.shared
let delegate = App()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()

#if QA
extension App {
    func verify() {
        report("menu")
        if CommandLine.arguments.contains("--baseline") {
            DispatchQueue.main.asyncAfter(deadline: .now()+3) { NSApp.terminate(nil) }
            return
        }
        let qa = UserDefaults.standard
        if !CommandLine.arguments.contains("--restore") {
            qa.removePersistentDomain(forName: "local.sumlet.qa")
        }
        if CommandLine.arguments.contains("--memory") {
            qa.set(NSStringFromSize(NSSize(width: 716, height: 502)), forKey: "panelSize.v1")
        }
        qa.set(sample, forKey: "notebook.v1")
        pinned = true
        show()
        if CommandLine.arguments.contains("--network") { rates.update(force: true) }
        if CommandLine.arguments.contains("--memory") {
            DispatchQueue.main.asyncAfter(deadline: .now()+3) { self.memoryTest(0) }
            return
        }
        if CommandLine.arguments.contains("--manual") { return }
        for (_, group) in examples {
            for line in group {
                let out = calculate(line, quote: rates.quote)
                precondition(!out.contains(where: { $0.hasPrefix("!") }), "Example failed: \(line) \(out)")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now()+1) { self.checkNetwork() }
    }
    private func checkNetwork() {
        if rates.busy {
            DispatchQueue.main.asyncAfter(deadline: .now()+0.5) { self.checkNetwork() }
            return
        }
        print("Rates",rates.dates,"offline",rates.offline)
        print("Login status", SMAppService.mainApp.status.rawValue)
        if CommandLine.arguments.contains("--restore") {
            precondition(panel!.frame.size == NSSize(width: 612, height: 392))
            print("Size restored in a fresh process", panel!.frame.size)
            NSApp.terminate(nil)
            return
        }
        precondition(editor.string == sample && books.names.count == 1)
        if CommandLine.arguments.contains("--bench") {
            benchmark()
            return
        }
        if CommandLine.arguments.contains("--soak") {
            typeBatch(1)
            return
        }
        if CommandLine.arguments.contains("--stress") {
            stress()
            return
        }
        report("open")
        if CommandLine.arguments.contains("--profile") || CommandLine.arguments.contains("--network") {
            hide()
            DispatchQueue.main.asyncAfter(deadline: .now()+4) {
                self.report("hidden")
                NSApp.terminate(nil)
            }
            return
        }
        checkInteractions()
        checkEdits()
        editor.string = "(1500000 RUB at 12% for 1 year) - 1 500 000 - 13%\n(1500000 RUB at 12% for 1 year)\n(1 500 000 руб под 12% на год) - 1 500 000 - 13%"
        editor.update(rates.quote, recolor: true)
        clickResult(0, "156 600,00 ₽")
        clickResult(1, "1 680 000,00 ₽")
        clickResult(2, "156 600,00 ₽")
        let car = "car credit 50 000 EUR at 2,5% for 5 years"
        editor.string = [car+" monthly", car+" total", car].joined(separator: "\n")
        editor.update(rates.quote, recolor: true)
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        take("credit", .darkAqua)
        clickResult(0,"887,37 € / mo")
        clickResult(1,"53 242,08 €")
        clickResult(2,"53 242,08 €")
        checkPaste("53 242,08 €")
        editor.string = "1.234"
        editor.update(rates.quote, recolor: true)
        clickResult(0,"1,234")
        checkPaste("1,234")
        Notebook.testBoard.releaseGlobally()
        editor.string = "1 800.5 - 50\n10 800,5 - 35\n500 USD - 20% in rub\n10 000 eur 5% for 3 years\n"
        editor.update(rates.quote, recolor: true)
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        take("phrases",.darkAqua)
        let before = calculate(editor.string, quote: rates.quote)
        rates.simulateFailure()
        precondition(!dot.isHidden && before == calculate(editor.string, quote: rates.quote))
        take("failure",.darkAqua)
        dot.isHidden = true
        editor.string = sample
        editor.update(rates.quote, recolor: true)
        editor.setSelectedRange(NSRange(location: sample.utf16.count, length: 0))
        take("light",.aqua)
        take("dark",.darkAqua)
        editor.insertText("20% off $250\n", replacementRange: editor.selectedRange())
        editor.insertText("a very long label that should wrap over two lines in this example: €40 + €5\n2+2", replacementRange: editor.selectedRange())
        editor.scrollRangeToVisible(editor.selectedRange())
        take("wrap",.aqua)
        DispatchQueue.main.asyncAfter(deadline: .now()+0.1) { self.checkUndo() }
    }
    private func checkInteractions() {
        let window = panel!
        let original = window.frame.size
        precondition(window.styleMask.contains(.resizable))
        let initialTitle = books.title
        titleField.selectText(nil)
        let field = titleField.currentEditor() as! NSTextView
        field.insertText("Мои расчёты", replacementRange: field.selectedRange())
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        print("Rename",books.title,titleField.frame,picker.frame, window.firstResponder === editor)
        precondition(books.title == "Мои расчёты" && titleField.frame.width > 84 && window.firstResponder === editor)
        precondition(window.contentView?.hitTest(NSPoint(x:window.frame.width/2,y:window.frame.height-20)) is Surface)
        editor.string = "План на месяц\nКредиты 300 000 + 500 000 RUB\nСбережения 10 000 eur 5% for 3 years\n\nЕжедневные расходы\nКофе 4 + обед 15 EUR\nБилеты 2 × 35 EUR"
        editor.update(rates.quote, recolor: true)
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        take("notes",.darkAqua)
        clickResult(1,"800 000,00 ₽")
        clickResult(2,"11 576,25 €")
        window.setContentSize(NSSize(width: 390,height: 205))
        window.contentView?.layoutSubtreeIfNeeded()
        editor.scrollRangeToVisible(NSRange(location: editor.string.utf16.count, length: 0))
        take("small", .aqua)
        let edge = window.contentView!.subviews.compactMap { $0 as? NotebookEdge }.first!
        precondition(edge.alphaValue == 1 && edge.frame.maxY == scroll.frame.maxY)
        precondition(edge.frame.width == scroll.frame.width && edge.hitTest(.zero) == nil)
        take("small-dark", .darkAqua)
        print("Small", window.frame.size,scroll.frame,editor.frame,editor.visibleRect,editor.textContainer!.containerSize)
        precondition(editor.frame.width == scroll.contentSize.width)
        clickResult(6,"70,00 €")
        editor.scrollRangeToVisible(NSRange(location: 0, length: 0))
        take("wrappedNotes", .darkAqua)
        precondition(edge.alphaValue == 0)
        print("Top gradient, resizing and return to top passed")
        clickResult(1,"800 000,00 ₽")
        window.setContentSize(NSSize(width: 697,height: 418))
        window.contentView?.layoutSubtreeIfNeeded()
        take("large", .aqua)
        print("Large",window.frame.size,scroll.frame,editor.frame,editor.visibleRect,editor.textContainer!.containerSize)
        precondition(editor.frame.width == scroll.contentSize.width)
        clickResult(5,"19,00 €")
        window.setContentSize(original)
        books.rename(initialTitle)
        updatePicker()
    }
    private func checkEdits() {
        editor.string = "price = 20\nprice * 3\n# test"
        editor.update(rates.quote, recolor: true)
        editor.insertText("125", replacementRange: NSRange(location: 8, length: 2))
        clickResult(1, "375")
        let layout = editor.layoutManager!
        func color(_ pos: Int) -> NSColor? {
            layout.temporaryAttribute(.foregroundColor, atCharacterIndex: pos, effectiveRange: nil) as? NSColor
        }
        precondition(color(18) == accent && color(23) == NSColor.secondaryLabelColor)
        editor.insertText("\n💡 пример\n", replacementRange: NSRange(location: 11, length: 1))
        clickResult(2, "375")
        editor.insertText("", replacementRange: NSRange(location: 11, length: 10))
        clickResult(1, "375")
        editor.insertText("#", replacementRange: NSRange(location: 12, length: 0))
        precondition(color(19) == NSColor.secondaryLabelColor)
        editor.insertText("", replacementRange: NSRange(location: 12, length: 1))
        precondition(color(18) == accent && color(12) == nil)
        print("Dependent answers, Unicode line insertion, deletion and syntax colors passed")
    }
    private func checkPaste(_ expected: String) {
        editor.selectAll(nil)
        editor.paste(nil)
        precondition(calculate(editor.string, quote: rates.quote) == [expected])
        print("Pasted", expected)
    }
    private func clickResult(_ i: Int, _ expected: String) {
        let board = Notebook.testBoard
        board.clearContents()
        let rect = editor.answerRect(i)
        let p = editor.convert(NSPoint(x: rect.maxX-12,y:rect.midY),to:nil)
        let window = panel!
        print("Testing result",i,rect,p)
        precondition(editor.visibleRect.contains(NSPoint(x:rect.midX,y:rect.midY)))
        let click = NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        window.sendEvent(click)
        let result = board.string(forType: .string)
        print("Copied", result ?? "nothing")
        precondition(result == expected)
    }
    private func checkUndo() {
        // The script injects text without real key events. Separate that fixture
        // from the user action under test before checking AppKit's undo stack.
        editor.undoManager?.removeAllActions()
        clear()
        precondition(editor.string.isEmpty)
        take("empty",.aqua)
        DispatchQueue.main.asyncAfter(deadline: .now()+0.1) { self.finishTest() }
    }
    private func finishTest() {
        editor.undoManager?.undo()
        precondition(editor.string.hasSuffix("2+2"))
        print("Clear and undo passed")
        panel?.setContentSize(NSSize(width: 612,height: 392))
        changed = false
        hide()
        DispatchQueue.main.asyncAfter(deadline: .now()+1) {
            self.report("hidden")
            NSApp.terminate(nil)
        }
    }
    // Process CPU time covers AppKit text editing, syntax coloring, parsing and
    // drawing. A private QA preference domain keeps real notebooks untouched.
    private func benchmark() {
        let start = clock()
        let wall = ProcessInfo.processInfo.systemUptime
        DispatchQueue.main.asyncAfter(deadline: .now()+4) {
            let duration = ProcessInfo.processInfo.systemUptime - wall
            print("Panel idle CPU percent",Double(clock()-start)*100/Double(CLOCKS_PER_SEC)/duration)
            self.report("Open idle")
            for lines in [6, 300, 1000] {
                autoreleasepool { self.measureEdits(lines) }
            }
            self.editor.undoManager?.removeAllActions()
            self.changed = false
            self.hide()
            DispatchQueue.main.asyncAfter(deadline: .now()+2) {
                self.report("Post edits")
                NSApp.terminate(nil)
            }
        }
    }

    private func measureEdits(_ count: Int) {
        let input = ["price = €120", "20% off price", "$250 in EUR", "2 hours 45 min in minutes", "today + 14 days", "Кредиты 300 000 + 500 000 RUB"]
        editor.string = (0..<count-1).map { input[$0 % input.count] }.joined(separator:"\n") + "\nprice + 1"
        editor.update(rates.quote, recolor: true)
        let range = NSRange(location: editor.string.utf16.count-1,length: 1)
        editor.scrollRangeToVisible(range)
        editor.undoManager?.removeAllActions()
        let runs = count > 300 ? 40 : 100
        var times = [Double]()
        var cpu = 0.0
        for i in 0..<(runs+5) {
            let time = ProcessInfo.processInfo.systemUptime
            let start = clock()
            autoreleasepool {
                editor.insertText(i % 2 == 0 ? "2" : "1", replacementRange: range)
                editor.displayIfNeeded()
            }
            if i>=5 {
                cpu += Double(clock()-start)
                times.append(1000*(ProcessInfo.processInfo.systemUptime-time))
            }
        }
        times.sort()
        print(String(format: "%d lines, %d edits, CPU %.3f ms/edit, wall p50 %.3f p95 %.3f ms",
                     count,runs,cpu*1000/Double(CLOCKS_PER_SEC)/Double(runs),times[runs/2],times[runs*95/100]))
        report("After \(count) lines")
    }

    // Let AppKit drain its event pool between batches and verify the final
    // edit reaches disk via the autosave timer before hiding the panel.
    private func typeBatch(_ batch: Int) {
        let last = NSRange(location: sample.utf16.count, length: 1)
        for i in 0..<100 {
            autoreleasepool {
                let range = batch == 1 && i == 0 ? editor.selectedRange() : last
                editor.insertText(String(i % 10), replacementRange: range)
                editor.displayIfNeeded()
            }
        }
        precondition(editor.string == sample + "9" && saveTimer?.isValid == true)
        if batch == 1 || batch == 5 || batch == 10 { report("Edits \(batch*100)") }
        if batch < 10 {
            DispatchQueue.main.asyncAfter(deadline: .now()+0.05) { self.typeBatch(batch+1) }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now()+1) {
                precondition(self.saveTimer == nil && !self.changed && Books().text == sample + "9")
                print("1000 edits and deferred autosave passed")
                self.hide()
                DispatchQueue.main.asyncAfter(deadline: .now()+4) {
                    self.report("settled")
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private func stress() {
        let row = NSMenuItem()
        let input = "10 000 eur 5% for 3 years"
        newBook()
        books.rename("Savings")
        editor.insertText(input, replacementRange: NSRange(location: 0, length: 0))
        row.tag = 0
        chooseBook(row)
        precondition(editor.string == sample && editor.undoManager?.canUndo != true)
        let reopened = Books()
        reopened.select(1)
        precondition(reopened.text == input && reopened.title == "Savings")
        repeatSwitches(row, 0)
    }
    private func repeatSwitches(_ row: NSMenuItem, _ n: Int) {
        for j in 0..<50 {
            autoreleasepool {
                row.tag = 1 - books.current
                chooseBook(row)
                precondition(editor.string == (row.tag == 0 ? sample : "10 000 eur 5% for 3 years"))
                if j % 5 == 0 {
                    panel?.setContentSize(NSSize(width: j % 10 == 0 ? 420 : 620, height: j % 10 == 0 ? 254 : 385))
                }
                if j == 49 {
                    hide()
                    show()
                }
            }
        }
        if n == 0 || n == 9 || n == 19 { report("Switches \((n+1)*50)") }
        if n < 19 {
            DispatchQueue.main.asyncAfter(deadline: .now()+0.05) { self.repeatSwitches(row,n+1) }
        } else {
            books.deleteCurrent()
            loadBook()
            precondition(books.title == "Savings" && books.names.count == 1 && editor.string.hasPrefix("10 000"))
            books.deleteCurrent()
            loadBook()
            precondition(books.names.count == 1 && editor.string.isEmpty && Books().text.isEmpty)
            print("Persistence, 1000 switches, 200 resizes, 20 panel cycles and deletion passed")
            hide()
            DispatchQueue.main.asyncAfter(deadline: .now()+3) {
                self.report("settled")
                NSApp.terminate(nil)
            }
        }
    }

    // Exercise real display cycles, letting the event and rendering queues drain.
    private func memoryTest(_ step: Int, scrollY: CGFloat = 0) {
        if step == 0 && rates.busy {
            DispatchQueue.main.asyncAfter(deadline: .now()+0.5) { self.memoryTest(0) }
            return
        }
        defer { fflush(stdout) }
        let size = NSSize(width: 716, height: 502)
        let selection = NSRange(location: 4, length: 3)
        let long = CommandLine.arguments.contains("--long")
        var y = scrollY
        switch step {
        case 0:
            print("Panel", panel!.frame.size, "scale", panel!.backingScaleFactor, "rates offline", rates.offline)
            print("Verified update build", UserDefaults.standard.integer(forKey: "updates.highest"))
            report("Open")
            for _ in 0..<(long ? 24 : 4) {
                editor.insertText("Кофе 120 + 20 EUR\n", replacementRange: editor.selectedRange())
            }
            if !CommandLine.arguments.contains("--no-resize") {
                panel!.setContentSize(NSSize(width: 624, height: 380))
                panel!.displayIfNeeded()
                panel!.setContentSize(size)
            }
            editor.setSelectedRange(selection)
            if long { editor.scrollToEndOfDocument(nil) }
        case 1:
            report("Edited")
            y = scroll.contentView.bounds.minY
            if long { precondition(y > 0) }
            hide()
        case 2:
            report("Hidden")
            show()
            precondition(panel!.contentView?.window === panel && editor.window === panel)
            precondition(editor.string.contains("Кофе") && editor.selectedRange() == selection)
            precondition(editor.undoManager?.canUndo == true && panel!.frame.size == size)
        case 3:
            report("Reopened")
            precondition(scroll.contentView.bounds.minY == y)
            editor.undoManager?.undo()
            precondition(editor.string == sample)
            hide()
        default:
            report("Hidden again")
            print("Scroll, selection, text, undo and size preservation passed")
            NSApp.terminate(nil)
            return
        }
        let offset = y
        DispatchQueue.main.asyncAfter(deadline: .now()+2) { self.memoryTest(step+1, scrollY: offset) }
    }

    private func report(_ label: String) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info)/MemoryLayout<integer_t>.size)
        let size = Int(count)
        let status = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: size) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        if status == KERN_SUCCESS { print(label,"physical footprint (KiB)",info.phys_footprint / 1024) }
    }
    private func take(_ name:String,_ appearance:NSAppearance.Name) {
        let view = panel!.contentView!
        panel?.appearance = NSAppearance(named: appearance)
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath:"build/\(name).png"))
    }
}
#endif
