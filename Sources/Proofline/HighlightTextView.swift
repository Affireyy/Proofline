import AppKit
import SwiftUI

enum PaneKind {
    case editor, before, after
}

/// An NSTextView with coloured, clickable highlights and a popover for each one.
struct HighlightTextView: NSViewRepresentable {
    @ObservedObject var model: ProofModel
    let kind: PaneKind

    private var text: String {
        switch kind {
        case .editor: model.text
        case .before: model.before
        case .after: model.after
        }
    }

    private var issues: [Issue] {
        switch kind {
        case .editor: model.issues
        case .before: model.beforeIssues
        case .after: model.afterIssues
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        // Both start at the same non-zero size so the text view resizes correctly with the window.
        let frame = NSRect(x: 0, y: 0, width: 500, height: 400)
        let scroll = NSScrollView(frame: frame)
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false

        let view = ClickTextView(frame: frame)
        view.minSize = .zero
        view.isHorizontallyResizable = false
        view.isRichText = false
        view.allowsUndo = kind == .editor
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 20, height: 20)
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        // The system's own corrections would compete with ours.
        view.isContinuousSpellCheckingEnabled = false
        view.isGrammarCheckingEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.delegate = context.coordinator
        view.onClick = { [weak coordinator = context.coordinator] index in
            coordinator?.clicked(at: index)
        }
        scroll.documentView = view
        context.coordinator.textView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let view = coordinator.textView, let storage = view.textStorage else { return }

        view.isEditable = kind == .editor && !model.isWorking
        if view.string != text {
            view.string = text
            view.undoManager?.removeAllActions()
        }

        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style,
        ]
        view.typingAttributes = base
        let color: NSColor = kind == .after ? .systemGreen : .systemRed

        storage.beginEditing()
        storage.setAttributes(base, range: NSRange(location: 0, length: storage.length))
        for issue in issues where NSMaxRange(issue.range) <= storage.length {
            storage.addAttributes([
                .backgroundColor: color.withAlphaComponent(0.22),
                .underlineStyle: NSUnderlineStyle.thick.rawValue,
                .underlineColor: color,
            ], range: issue.range)
        }
        storage.endEditing()

        if let shown = coordinator.shownIssue, !issues.contains(where: { $0.id == shown }) {
            coordinator.popover.close()
        }

        let mine = kind == .editor ? !model.showSplit : kind == .after
        if mine, let id = model.focusedIssue, let issue = issues.first(where: { $0.id == id }) {
            Task { @MainActor in
                model.focusedIssue = nil
                view.scrollRangeToVisible(issue.range)
                coordinator.show(issue)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: HighlightTextView
        weak var textView: ClickTextView?
        let popover = NSPopover()
        var shownIssue: UUID?

        init(_ parent: HighlightTextView) {
            self.parent = parent
            super.init()
            popover.behavior = .transient
        }

        func textDidChange(_ notification: Notification) {
            guard let view = textView else { return }
            popover.close()
            parent.model.userEdited(view.string)
        }

        func clicked(at index: Int) {
            guard let issue = parent.issues.first(where: { NSLocationInRange(index, $0.range) }) else { return }
            show(issue)
        }

        func show(_ issue: Issue) {
            guard let view = textView, view.window != nil,
                  let layout = view.layoutManager, let container = view.textContainer else { return }
            popover.close()
            let glyphs = layout.glyphRange(forCharacterRange: issue.range, actualCharacterRange: nil)
            var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            rect.origin.x += view.textContainerOrigin.x
            rect.origin.y += view.textContainerOrigin.y

            let card = IssueCard(model: parent.model, id: issue.id, kind: parent.kind) { [weak self] in
                self?.popover.close()
            }
            let host = NSHostingController(rootView: card)
            host.sizingOptions = .preferredContentSize
            popover.contentViewController = host
            shownIssue = issue.id
            popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
            parent.model.explain(issue.id)
        }
    }
}

final class ClickTextView: NSTextView {
    var onClick: ((Int) -> Void)?

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        super.mouseDown(with: event)   // returns once the mouse is released
        guard selectedRange().length == 0,
              let layout = layoutManager, let container = textContainer,
              !string.isEmpty else { return }
        let inContainer = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layout.glyphIndex(for: inContainer, in: container)
        let bounds = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        if bounds.contains(inContainer) {
            onClick?(layout.characterIndexForGlyph(at: glyph))
        }
    }
}
