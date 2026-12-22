import MudletCore
import SwiftUI
import UIKit

/// The Lua field's text, in UIKit, as SwiftUI's TextEditor always wraps its lines and cannot number them: each line on
/// one line, its number beside it, a long one scrolling sideways. As tall as its lines, it scrolls with its page. A new
/// line is indented as it is typed (`LuaEditing.autoIndent`).
struct LuaEditor: UIViewRepresentable {
    @Binding var code: String
    let model: LuaFieldModel

    func makeUIView(context: Context) -> LuaEditorView {
        let view = LuaEditorView(keys: LuaKeys(model: model))
        view.show(code)
        view.find = context.environment.luaFind
        model.attach(view)
        return view
    }

    func updateUIView(_ view: LuaEditorView, context: Context) {
        view.onChange = { code = $0 }
        view.onCursor = { [weak model] in model?.cursorMoved() }
        view.follow(code) { code }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LuaEditorView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 320, height: uiView.fittingHeight)
    }
}

/// What the keys over the keyboard, and the page around the field, do in it
@MainActor
@Observable
final class LuaFieldModel {
    /// Mudlet's functions to offer for the name being typed at the cursor
    private(set) var offered: [LuaFunction] = []
    @ObservationIgnored private(set) weak var view: LuaEditorView?
    /// Asked for before a list made the field's row
    @ObservationIgnored private var pendingLine: Int?

    func attach(_ view: LuaEditorView) {
        self.view = view
        if let line = pendingLine { view.go(toLine: line) }
        pendingLine = nil
    }

    /// Mudlet's functions, from its lua-function-list.json as Android's assets have it
    private static let functions: [LuaFunction] = {
        guard let url = Bundle.main.url(forResource: "LuaFunctions", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return [] }
        return LuaEditing.functions(json: data)
    }()

    func cursorMoved() {
        guard let view else { return }
        let at = view.selection
        let prefix = at.length == 0 ? LuaEditing.completionPrefix(view.code, cursor: at.location) : nil
        let now = prefix.map { LuaEditing.completions($0, functions: Self.functions) } ?? []
        if now != offered { offered = now }
    }

    /// Types symbol over what is selected
    func type(_ symbol: String) {
        edit { LuaEditing.insert(symbol, in: $0, from: $1.location, to: NSMaxRange($1)) }
    }

    /// Types snippet over what is selected, the cursor left where its mark is
    func type(snippet: String) {
        edit { LuaEditing.insertSnippet(snippet, in: $0, from: $1.location, to: NSMaxRange($1)) }
    }

    /// Moves the lines selected a step deeper, or types the step where nothing is
    func indent() {
        guard let view else { return }
        view.endComposing()
        let at = view.selection
        let deeper = LuaEditing.indent(view.code, from: at.location, to: NSMaxRange(at))
        view.apply(
            LuaEdit(deeper.text, cursor: deeper.selected.lowerBound), selecting: deeper.selected.count)
    }

    func complete(_ function: LuaFunction) {
        view?.endComposing()
        guard let view, LuaEditing.completionPrefix(view.code, cursor: NSMaxRange(view.selection)) != nil else {
            return
        }
        edit { LuaEditing.complete($0, cursor: NSMaxRange($1), with: function) }
    }

    func go(toLine line: Int) {
        if let view { view.go(toLine: line) } else { pendingLine = line }
    }

    private func edit(_ change: (String, NSRange) -> LuaEdit) {
        guard let view else { return }
        view.endComposing()
        view.apply(change(view.code, view.selection))
    }
}

/// The Lua field last typed in of a page whose own search has Command-F too
@MainActor final class LuaFind {
    weak var field: LuaTextView?

    /// Selects what the find bar looks for, where it finds in the Lua: its field has the cursor then, not the text view,
    /// and its Command-F is the page's. Not from another of the page's fields, as the bar can stay open beside it.
    func again() -> Bool {
        guard let field, let window = field.window, field.findInteraction?.isFindNavigatorVisible == true,
            !hasAnotherField(window, than: field)
        else { return false }
        field.findHere()
        return true
    }

    // The find bar's own field is in the keyboard's window
    private func hasAnotherField(_ view: UIView, than field: LuaTextView) -> Bool {
        (view.isFirstResponder && view is any UITextInput && view !== field)
            || view.subviews.contains { hasAnotherField($0, than: field) }
    }
}

extension EnvironmentValues {
    @Entry var luaFind: LuaFind?
}

/// A text view whose page scrolls for it: the system's Find asks it to show what it found
final class LuaTextView: UITextView {
    var found: (NSRange) -> Void = { _ in }
    var allSelected: () -> Void = {}

    override func scrollRangeToVisible(_ range: NSRange) { found(range) }

    override func selectAll(_ sender: Any?) {
        super.selectAll(sender)
        allSelected()
    }

    // The script library's search, on One page, and the game's have the key too, and could take it first
    override var keyCommands: [UIKeyCommand]? {
        guard isFindInteractionEnabled else { return super.keyCommands }
        let find = UIKeyCommand(input: "f", modifierFlags: .command, action: #selector(findHere))
        find.wantsPriorityOverSystemBehavior = true
        return (super.keyCommands ?? []) + [find]
    }

    @objc func findHere() { findInteraction?.presentFindNavigator(showingReplace: false) }
}

/// The text view, with its lines' numbers beside it
final class LuaEditorView: UIView {
    var onChange: (String) -> Void = { _ in }
    var onCursor: () -> Void = {}
    var find: LuaFind?

    private let text = LuaEditorView.textView()
    private let numbers = LuaEditorView.textView()
    /// Scrolls the text sideways alone
    private let sideways = UIScrollView()
    private var lines = 0
    private var goesToLine: Int?
    /// The text as the page last heard of it, or gave it
    private var known = ""
    private var showing = false
    private var lastSelection = NSRange(location: 0, length: 0)
    /// Whether it was the selection's start that last moved
    private var startMoved = false
    /// Whether the page is kept at the selection, whatever has it laid out again
    private var followsSelection = true
    private var lastHeight: CGFloat = 0

    private static let inset: CGFloat = 8
    private static let leastHeight: CGFloat = 160

    init(keys: LuaKeys) {
        super.init(frame: .zero)
        // Lua reads from the left in every language
        semanticContentAttribute = .forceLeftToRight
        text.delegate = self
        text.layoutManager.delegate = self
        text.accessibilityLabel = String(localized: .scriptsLua)
        text.autocorrectionType = .no
        text.autocapitalizationType = .none
        text.spellCheckingType = .no
        text.smartQuotesType = .no
        text.smartDashesType = .no
        text.smartInsertDeleteType = .no
        text.inputAccessoryView = LuaKeysBar(keys)
        text.isFindInteractionEnabled = true
        text.found = { [weak self] in self?.showFound($0) }
        text.allSelected = { [weak self] in self?.leavesPage() }
        text.textStorage.delegate = self
        numbers.isEditable = false
        numbers.isSelectable = false
        numbers.isUserInteractionEnabled = false
        numbers.accessibilityElementsHidden = true
        sideways.showsVerticalScrollIndicator = false
        sideways.alwaysBounceVertical = false
        sideways.addSubview(text)
        addSubview(numbers)
        addSubview(sideways)
        style()
        number()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: LuaEditorView, _) in
            view.style()
            view.resized()
        }
        // The keyboard may come over the cursor's line, though the field's top stays in view
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardShown), name: UIResponder.keyboardDidShowNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    // TextKit 1, whose layout manager says how wide the longest line is
    private static func textView() -> LuaTextView {
        let view = LuaTextView(usingTextLayoutManager: false)
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: inset, left: 0, bottom: inset, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.textContainer.widthTracksTextView = false
        view.textContainer.size = CGSize(
            width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.adjustsFontForContentSizeCategory = true
        return view
    }

    // MARK: The text

    var code: String { text.text }
    var selection: NSRange { text.selectedRange }

    /// Keeps what an input method is composing as it is, as an edit beside it would garble it
    func endComposing() {
        if text.markedTextRange != nil { text.unmarkText() }
    }

    /// SwiftUI's update of the field with the code it has, given, which in a list's row can be the code as it was a key
    /// earlier: taken for a change made elsewhere, it would undo that key and start the cursor over. present is asked
    /// once the update is over, when it is the code of now.
    func follow(_ given: String, present: @escaping @MainActor () -> String) {
        guard given != text.text else { return }
        DispatchQueue.main.async { [weak self] in self?.show(present()) }
    }

    /// The code as something other than typing here made it: an Undo, a Discard, another item's. The cursor starts over.
    func show(_ code: String) {
        guard code != text.text else { return }
        // SwiftUI is updating the page, which the keys' model is not to change meanwhile
        showing = true
        defer { showing = false }
        text.text = code
        known = code
        text.selectedRange = NSRange(location: 0, length: 0)
        sideways.contentOffset = .zero
        style()
        number()
        resized()
        // A Discard is under the Lua, and the field, of a new height, may still have the focus
        leavesPage()
        // What was offered for the name typed goes, once SwiftUI is done
        DispatchQueue.main.async { [weak self] in self?.onCursor() }
    }

    /// Makes edit of the text, as one step for the keyboard's undo
    func apply(_ edit: LuaEdit, selecting length: Int = 0) {
        let old = Array(text.text.utf16)
        let new = Array(edit.text.utf16)
        let start = zip(old, new).prefix { $0 == $1 }.count
        let end = zip(old[start...].reversed(), new[start...].reversed()).prefix { $0 == $1 }.count
        if let from = text.position(from: text.beginningOfDocument, offset: start),
            let to = text.position(from: text.beginningOfDocument, offset: old.count - end),
            let range = text.textRange(from: from, to: to)
        {
            text.replace(range, withText: String(decoding: new[start..<(new.count - end)], as: UTF16.self))
        }
        text.selectedRange = NSRange(location: min(edit.cursor, new.count), length: length)
        // Either end of the lines an Indent moved may be the one the player is not at
        if length > 0 { leavesPage() }
        changed()
    }

    /// Puts the cursor at the start of line, from 1, and the focus in the field, once it is on the screen
    func go(toLine line: Int) {
        guard window != nil else {
            goesToLine = line
            return
        }
        text.selectedRange = NSRange(location: LuaEditing.lineStart(code, line: line), length: 0)
        text.becomeFirstResponder()
        followsSelection = true
        showCursor()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, let line = goesToLine else { return }
        goesToLine = nil
        go(toLine: line)
    }

    private func changed() {
        number()
        resized()
        known = text.text
        onChange(known)
        onCursor()
        showCursor()
    }

    // MARK: How it looks

    private var lineHeight: CGFloat { font.lineHeight.rounded(.up) }

    private var digitWidth: CGFloat { ("0" as NSString).size(withAttributes: [.font: font]).width }

    private var font: UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(
            for: .monospacedSystemFont(ofSize: 17, weight: .regular), compatibleWith: traitCollection)
    }

    // Every line as high as the next, whatever is in it, such as an emoji: the numbers stay beside their lines
    private func style() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        paragraph.alignment = .left
        paragraph.baseWritingDirection = .leftToRight
        // A tab past the last of the default stops would go to the next line
        paragraph.tabStops = []
        paragraph.defaultTabInterval = 4 * digitWidth
        let of: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: UIColor.label, .paragraphStyle: paragraph,
        ]
        text.textStorage.setAttributes(of, range: NSRange(location: 0, length: text.textStorage.length))
        textStyle = of
        text.typingAttributes = of
        numberStyle = of
        numberStyle[.foregroundColor] = UIColor.label.withAlphaComponent(0.7)
        lines = 0
        number()
    }

    private var textStyle: [NSAttributedString.Key: Any] = [:]
    private var numberStyle: [NSAttributedString.Key: Any] = [:]

    private func number() {
        let now = LuaEditing.lineCount(text.text)
        guard now != lines else { return }
        lines = now
        // Padded, so that they end one under another: the font gives each digit and space one width
        let wide = String(now).count
        let all = (1...now).map { String(repeating: " ", count: wide - String($0).count) + String($0) }
        numbers.attributedText = NSAttributedString(string: all.joined(separator: "\n"), attributes: numberStyle)
    }

    /// The height of all its lines, which none wraps, or a few where it has fewer
    var fittingHeight: CGFloat { max(CGFloat(lines) * lineHeight + 2 * Self.inset, Self.leastHeight) }

    private func resized() {
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let digits = CGFloat(String(max(lines, 1)).count)
        let gutter = (digits * digitWidth).rounded(.up)
        numbers.frame = CGRect(x: 0, y: 0, width: gutter, height: bounds.height)
        let left = gutter + 12
        sideways.frame = CGRect(x: left, y: 0, width: max(bounds.width - left, 0), height: bounds.height)
        text.layoutManager.ensureLayout(for: text.textContainer)
        let longest = text.layoutManager.usedRect(for: text.textContainer).width
        // Room for the cursor past the longest line, and at least the field's own, so a tap beside a short one is in it
        let size = CGSize(width: max(longest.rounded(.up) + 16, sideways.bounds.width), height: bounds.height)
        text.frame = CGRect(origin: .zero, size: size)
        sideways.contentSize = size
        // The page can give the field its new height later than the cursor's line was shown, as after a long paste
        if bounds.height != lastHeight {
            lastHeight = bounds.height
            showCursor()
        }
    }

    /// Keeps the cursor's line in what shows of the page, and the cursor in what shows of the line; of a selection, the
    /// end that moved
    private func showCursor() {
        let now = text.selectedRange
        if now != lastSelection {
            // Shift and an arrow can take the end that moves past the one that stays
            let end = NSMaxRange(now)
            startMoved =
                now.location != lastSelection.location
                && (end == NSMaxRange(lastSelection) || end == lastSelection.location)
            lastSelection = now
            followsSelection = true
        }
        guard followsSelection else { return }
        // Once the page has given the field its new height
        DispatchQueue.main.async { [weak self] in
            guard let self, followsSelection, text.isFirstResponder, let selected = text.selectedTextRange else {
                return
            }
            layoutIfNeeded()
            scroll(to: text.caretRect(for: startMoved ? selected.start : selected.end))
        }
    }

    /// Has the page stay where it is until the selection changes again
    private func leavesPage() {
        lastSelection = text.selectedRange
        followsSelection = false
    }

    private func showFound(_ range: NSRange) {
        guard let from = text.position(from: text.beginningOfDocument, offset: range.location),
            let to = text.position(from: from, offset: range.length), let found = text.textRange(from: from, to: to)
        else { return }
        layoutIfNeeded()
        scroll(to: text.firstRect(for: found))
    }

    /// Scrolls the text and the page to part of the text
    private func scroll(to part: CGRect) {
        let shown = part.insetBy(dx: -12, dy: -12)
        sideways.scrollRectToVisible(shown, animated: false)
        var above = superview
        while let view = above, !(view is UIScrollView) { above = view.superview }
        guard let page = above as? UIScrollView else { return }
        page.layoutIfNeeded()
        page.scrollRectToVisible(text.convert(shown, to: page), animated: false)
    }

    @objc private func keyboardShown() { showCursor() }
}

extension LuaEditorView: UITextViewDelegate {
    func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText typed: String) -> Bool {
        guard typed == "\n", view.markedTextRange == nil else { return true }
        let edit = LuaEditing.pressReturn(in: view.text, from: range.location, to: NSMaxRange(range))
        // The text view's own way is left alone where it does the same
        guard edit != LuaEditing.insert(typed, in: view.text, from: range.location, to: NSMaxRange(range)) else {
            return true
        }
        apply(edit)
        return false
    }

    // A tap at the start of the code moves no cursor, and the keyboard it brings may cover it
    func textViewDidBeginEditing(_ view: UITextView) {
        followsSelection = true
        find?.field = text
    }

    func textViewDidChange(_ view: UITextView) { changed() }

    func textViewDidChangeSelection(_ view: UITextView) {
        guard !showing else { return }
        // UIKit takes them from the text before the cursor, of which an empty field has none
        view.typingAttributes = textStyle
        onCursor()
        showCursor()
    }
}

// UIKit calls this and the next on the main thread, as the text view is edited and laid out there, though the SDK does
// not say so
extension LuaEditorView: @preconcurrency NSTextStorageDelegate {
    // What the system's Find replaces may come with no word to the text view's delegate, and would not be saved
    func textStorage(
        _ storage: NSTextStorage, didProcessEditing edited: NSTextStorage.EditActions, range: NSRange,
        changeInLength delta: Int
    ) {
        guard edited.contains(.editedCharacters), !showing else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, text.text != known else { return }
            changed()
        }
    }
}

extension LuaEditorView: @preconcurrency NSLayoutManagerDelegate {
    // Lua takes these as space or as part of a string, where the layout manager would start a line, a paragraph or, at a
    // form feed, a page there is none of: the lines would no longer be beside their numbers, or not be drawn
    func layoutManager(
        _ manager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction,
        forControlCharacterAt at: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        guard let storage = manager.textStorage, at < storage.length else { return action }
        // Not its string, which is copied whole each time, and this is asked at every line's end
        let text = storage.mutableString
        return switch text.character(at: at) {
        case 0x0B, 0x0C, 0x85, 0x2028, 0x2029: .zeroAdvancement
        case 0x0D where LuaEditing.returnEndsNoLine(text, at: at): .zeroAdvancement
        default: action
        }
    }
}

/// The keys over the keyboard, as tall as their rows, which come and go with the names there are to offer
final class LuaKeysBar: UIInputView {
    private let host: UIHostingController<LuaKeysHeight>
    private var height: CGFloat

    init(_ keys: LuaKeys) {
        host = UIHostingController(rootView: LuaKeysHeight(keys: keys) { _ in })
        // The keyboard is under the bar, which is not to make room for it
        host.safeAreaRegions = []
        height = host.sizeThatFits(in: CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude)).height
        super.init(frame: .zero, inputViewStyle: .keyboard)
        // What has UIKit take an accessory's height from its intrinsicContentSize: it gives one of no height no room
        autoresizingMask = .flexibleHeight
        host.rootView = LuaKeysHeight(keys: keys) { [weak self] in self?.grow(to: $0) }
        guard let view = host.view else { return }
        view.backgroundColor = .clear
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            // Beside the camera's cutout on a phone on its side
            view.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    // At the foot of the screen, as with a hardware keyboard, the keys stay above the home indicator
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: height + safeAreaInsets.bottom)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        invalidateIntrinsicContentSize()
    }

    private func grow(to height: CGFloat) {
        guard height != self.height else { return }
        self.height = height
        invalidateIntrinsicContentSize()
    }
}

/// The keys, telling how tall they are whatever room they have
struct LuaKeysHeight: View {
    let keys: LuaKeys
    let changed: @MainActor (CGFloat) -> Void

    var body: some View {
        keys
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                changed($0)
            }
    }
}
