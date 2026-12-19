import AppKit

func adaptive(_ day: Int, _ night: Int) -> NSColor {
    NSColor(name: nil) { appearance in
        let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day
        return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                       blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}
let accent = adaptive(0x514bce, 0xaaa3ff)
let resultColor = adaptive(0x007963, 0x63e5ba)
let paper = adaptive(0xffffff, 0x202126)

final class Notebook: NSTextView, NSTextStorageDelegate {
    private var editedCharacters: NSRange?
    private var multipleEdits = false
    private let gutter: CGFloat = 179
    private var answers = [String]()
    private var starts = [Int]()
    private var copied: Int?
    private var cancelCopy: DispatchWorkItem?
    private static let face = NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .regular)
    private static let highlights = try! NSRegularExpression(pattern: #"(#|//).*|[+×÷*/%=−^–-]|\b(to|in|of|off|at|for|from|until|over|is|what|plus|minus|and|times|ago)\b|\b(?i:под|на|годовых|в|до|от|через|кредит|ипотека|испотека|вклад|ежемесячно|итого|плюс|минус|руб(?:ль|ля|лей|ли|лях)?|евро|доллар(?:а|ов|ы|ах)?|юсд)\b|\b[A-Z]{3}\b"#)
    var close: (() -> Void)?

    func configure() {
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        drawsBackground = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        minSize = NSSize(width: 0, height: frame.height)
        textContainerInset = NSSize(width: 19, height: 8)
        textContainer?.widthTracksTextView = false
        textContainer?.containerSize = NSSize(width: frame.width - gutter - 28, height: .greatestFiniteMagnitude)
        textContainer?.lineFragmentPadding = 0
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        smartInsertDeleteEnabled = false
        insertionPointColor = accent
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = 13
        style.lineSpacing = 3
        defaultParagraphStyle = style
        typingAttributes = [.font: Self.face, .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
        font = Self.face
        textColor = .labelColor
        setAccessibilityLabel("Calculation notebook")
        textStorage?.delegate = self
    }

    func fitViewport(_ size: NSSize) {
        let width = max(1, size.width - gutter - 28)
        if minSize.height != size.height {
            minSize = NSSize(width: 0, height: size.height)
        }
        if textContainer?.containerSize.width != width {
            textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        }
        setFrameSize(NSSize(width: size.width, height: max(size.height,frame.height)))
        sizeToFit()
        needsDisplay = true
    }

    func textStorage(_ textStorage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions,
                     range editedRange: NSRange, changeInLength delta: Int) {
        guard mask.contains(.editedCharacters) else { return }
        if editedCharacters != nil { multipleEdits = true }
        editedCharacters = editedRange
    }

    func update(_ quote: Quote, recolor: Bool) {
        let input = string
        answers = calculate(input, quote: quote)
        copied = nil
        if recolor, let layout = layoutManager {
            let text = input as NSString
            // TextKit carries temporary attributes along with unchanged text.
            // Recolor whole affected paragraphs, including both sides of a join.
            var range = NSRange(location: 0, length: text.length)
            if let edit = editedCharacters, !multipleEdits, !starts.isEmpty,
               NSMaxRange(edit) <= text.length {
                let left = max(0, edit.location-1)
                let end = min(text.length, NSMaxRange(edit)+1)
                range = text.lineRange(for: NSRange(location: left, length: end-left))
            }
            editedCharacters = nil
            multipleEdits = false
            starts.removeAll(keepingCapacity: true)
            starts.reserveCapacity(answers.count)
            starts.append(0)
            for (index, ch) in input.utf16.enumerated() where ch == 10 { starts.append(index+1) }
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
            Self.highlights.enumerateMatches(in: input, range: range) { match, _, _ in
                guard let match else { return }
                let comment = match.range(at: 1).location != NSNotFound
                layout.addTemporaryAttribute(.foregroundColor, value: comment ? NSColor.secondaryLabelColor : accent,
                                             forCharacterRange: match.range)
            }
        }
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    func answerRect(_ line: Int) -> NSRect {
        guard let layout = layoutManager, starts.indices.contains(line), starts[line] < (textStorage?.length ?? 0) else { return .zero }
        let glyph = layout.glyphIndexForCharacter(at: starts[line])
        let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        return NSRect(x: bounds.width - gutter, y: textContainerOrigin.y + fragment.minY - 5, width: gutter - 19, height: 30)
    }
    private func line(at offset: Int) -> Int {
        var lo = 0, hi = starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if starts[mid] <= offset { lo = mid + 1 } else { hi = mid }
        }
        return max(0,lo-1)
    }
    private var currentLine: Int { line(at: selectedRange().location) }
    private func firstLine(in area: NSRect) -> Int {
        guard area.minY > 50, let layout = layoutManager, let container = textContainer else { return 0 }
        let point = NSPoint(x: 0, y: area.minY-40)
        return line(at: layout.characterIndex(for: point, in: container, fractionOfDistanceBetweenInsertionPoints: nil))
    }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        super.draw(dirtyRect)
        NSGraphicsContext.restoreGraphicsState()
        if string.isEmpty {
            ("Try  20% off €85" as NSString).draw(at: textContainerOrigin, withAttributes: [.font: Self.face, .foregroundColor: NSColor.placeholderTextColor])
            return
        }
        let active = currentLine
        for i in answers.indices.dropFirst(firstLine(in: dirtyRect)) {
            let frame = answerRect(i)
            if frame.minY > dirtyRect.maxY { break }
            let answer = answers[i]
            if answer.isEmpty || !dirtyRect.intersects(frame) { continue }
            let failed = answer.hasPrefix("!")
            let message = failed ? String(answer.dropFirst()) : answer
            let value = (copied == i ? "Copied" : message) as NSString
            let color: NSColor = failed ? .secondaryLabelColor : (copied == i ? accent : resultColor)
            var size: CGFloat = failed ? 12 : 16
            var attributes: [NSAttributedString.Key:Any] = [.foregroundColor: color]
            var extent: NSSize
            repeat {
                attributes[.font] = NSFont.monospacedDigitSystemFont(ofSize: size, weight: failed ? .regular : .medium)
                extent = value.size(withAttributes: attributes)
                size -= 0.5
            } while extent.width > frame.width && size >= 10
            let x = max(frame.minX, frame.maxX - extent.width)
            if active == i && !failed {
                color.withAlphaComponent(0.08).setFill()
                NSBezierPath(roundedRect: NSRect(x: x-7, y: frame.midY-13, width: frame.maxX-x+14, height: 26), xRadius: 7, yRadius: 7).fill()
            }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: frame.insetBy(dx: -1, dy: 0)).addClip()
            value.draw(at: NSPoint(x: x, y: round(frame.midY - extent.height/2)), withAttributes: attributes)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    #if QA
    static let testBoard = NSPasteboard.withUniqueName()
    #endif
    private var clipboard: NSPasteboard {
        #if QA
        Self.testBoard
        #else
        NSPasteboard.general
        #endif
    }
    private var copiedRevision: Int?
    func copyAnswer(_ index: Int? = nil) {
        let i = index ?? currentLine
        guard answers.indices.contains(i), !answers[i].isEmpty, !answers[i].hasPrefix("!") else { NSSound.beep(); return }
        let board = clipboard
        board.clearContents()
        guard board.setString(answers[i], forType: .string) else {return}
        copiedRevision = board.changeCount
        copied = i
        needsDisplay = true
        cancelCopy?.cancel()
        let cancel = DispatchWorkItem { [weak self] in self?.copied = nil; self?.needsDisplay = true }
        cancelCopy = cancel
        DispatchQueue.main.asyncAfter(deadline: .now()+0.75, execute: cancel)
    }
    // Use the same coordinates as draw(), including padding around the last digit.
    // TextKit's insertion index can point to the following paragraph in this margin.
    private func visitResults(_ visit: (Int, NSRect) -> Bool) {
        let area = visibleRect
        for i in answers.indices.dropFirst(firstLine(in: area)) {
            let rect = answerRect(i)
            if rect.minY > area.maxY { break }
            if answers[i].isEmpty || answers[i].hasPrefix("!") { continue }
            let hit = rect.insetBy(dx: -6, dy: 0).intersection(area)
            if !hit.isEmpty && visit(i,hit) { break }
        }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    func copyIfResult(at location: NSPoint) -> Bool {
        let p = convert(location, from: nil)
        if p.x >= bounds.width - gutter - 6 && visibleRect.contains(p) {
            var match: Int?
            visitResults { index, rect in
                guard rect.contains(p) else {return false}
                match = index
                return true
            }
            if let match { copyAnswer(match); return true }
        }
        return false
    }
    override func resetCursorRects() {
        super.resetCursorRects()
        visitResults { _, rect in
            addCursorRect(rect, cursor: .pointingHand)
            return false
        }
    }
    override func cancelOperation(_ sender: Any?) { close?() }
    override func paste(_ sender: Any?) {
        let board = clipboard
        guard copiedRevision == board.changeCount, var value = board.string(forType: .string) else {
            pasteAsPlainText(sender)
            return
        }
        // Keep the public clipboard formatted. Only disambiguate our own results
        // when reusing them as input, where "1,234" normally means 1234.
        if value.hasSuffix(" / mo") { value.removeLast(5) }
        if let comma = value.firstIndex(of: ",") {
            let places = value[value.index(after: comma)...].prefix(while: { $0.isNumber })
            if places.count == 3 && !value[..<comma].contains("\u{a0}") {
                value.replaceSubrange(comma...comma, with: ".")
            }
        }
        insertText(value, replacementRange: selectedRange())
    }
    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        if let replacementString, (string as NSString).length - affectedCharRange.length + replacementString.utf16.count > 65536 {
            NSSound.beep()
            return false
        }
        return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
    }
}
