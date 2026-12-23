import AppKit
import SwiftUI

private final class ScriptTextView: NSTextView {
    override func setFrameSize(_ newSize: NSSize) {
        let margin = max(27, (newSize.width - 710) / 2)
        if abs(textContainerInset.width - margin) > 1 {
            textContainerInset = NSSize(width: margin, height: 42)
        }
        super.setFrameSize(newSize)
    }
}

struct Reader: NSViewRepresentable {
    let document: ScriptDocument
    let notes: [ReviewNote]
    let showMetadata: Bool
    let activeLine: Int?
    let spokenRange: NSRange?
    let scrollRequest: ScrollRequest?
    var onSelection: ([Anchor]) -> Void
    var onComment: ([Anchor]) -> Void
    var onPlay: (Int) -> Void
    var onNote: (ReviewNote) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let view = ScriptTextView()
        view.isEditable = false; view.isSelectable = true; view.allowsUndo = false
        view.drawsBackground = false; view.textContainerInset = NSSize(width: 32, height: 42)
        view.isVerticallyResizable = true; view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]; view.textContainer?.widthTracksTextView = true
        view.textContainer?.lineFragmentPadding = 0
        view.selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor, .foregroundColor: NSColor.selectedTextColor]
        view.delegate = context.coordinator
        let scroll = NSScrollView(); scroll.documentView = view; scroll.drawsBackground = false
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        let coordinator = context.coordinator; coordinator.parent = self
        if coordinator.previousDocument != document.fingerprint || coordinator.previousMetadata != showMetadata || coordinator.previousNotes != notes {
            let oldSelection = view.selectedRange()
            let sameDocument = coordinator.previousDocument == document.fingerprint && coordinator.previousMetadata == showMetadata
            coordinator.previousDocument = document.fingerprint; coordinator.previousNotes = notes; coordinator.previousMetadata = showMetadata
            coordinator.build(in: view)
            if sameDocument, NSMaxRange(oldSelection) <= view.string.utf16.count { view.setSelectedRange(oldSelection) }
            else { view.setSelectedRange(NSRange(location: 0, length: 0)) }
            coordinator.lastActive = nil
        }
        coordinator.highlight(in: view)
        if let request = scrollRequest, request != coordinator.lastScroll {
            coordinator.lastScroll = request
            if let range = coordinator.ranges[request.line] { view.scrollRangeToVisible(range) }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: Reader
        var previousDocument: String?
        var previousMetadata = false
        var previousNotes: [ReviewNote] = []
        var ranges: [Int: NSRange] = [:]
        var lastActive: Int?
        var lastScroll: ScrollRequest?
        init(_ parent: Reader) { self.parent = parent }
        func style(font: NSFont, color: NSColor, spacing: CGFloat, lineSpacing: CGFloat = 5, before: CGFloat = 0) -> [NSAttributedString.Key: Any] {
            let paragraph = NSMutableParagraphStyle(); paragraph.paragraphSpacing = spacing; paragraph.lineSpacing = lineSpacing; paragraph.paragraphSpacingBefore = before
            return [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
        }
        func build(in view: NSTextView) {
            let content = NSMutableAttributedString(); ranges.removeAll()
            let title = style(font: NSFont(name: "Georgia", size: 32) ?? .systemFont(ofSize: 32, weight: .regular), color: ReviewPalette.ink, spacing: 13, lineSpacing: 6)
            content.append(NSAttributedString(string: parent.document.title + "\n", attributes: title))
            let words = parent.document.wordCount
            content.append(NSAttributedString(string: "\(words.formatted()) spoken words  ·  ~\(Int(ceil(Double(words) / 150))) min\n\n", attributes: style(font: .systemFont(ofSize: 12, weight: .medium), color: ReviewPalette.secondary, spacing: 11)))
            for block in parent.document.blocks {
                let attributes: [NSAttributedString.Key: Any]
                switch block.kind {
                case .heading(let level):
                    attributes = style(font: .systemFont(ofSize: level <= 2 ? 20 : 15, weight: .semibold), color: level <= 2 ? ReviewPalette.accent : ReviewPalette.secondary, spacing: 12, lineSpacing: 4, before: level <= 2 ? 18 : 8)
                case .narration:
                    attributes = style(font: NSFont(name: "Georgia", size: 18) ?? .systemFont(ofSize: 18), color: ReviewPalette.ink, spacing: 19, lineSpacing: 8)
                case .metadata:
                    if !parent.showMetadata { continue }
                    attributes = style(font: .monospacedSystemFont(ofSize: 11, weight: .regular), color: ReviewPalette.secondary, spacing: 10, lineSpacing: 4)
                }
                let start = content.length
                content.append(NSAttributedString(string: block.text + "\n", attributes: attributes))
                ranges[block.id] = NSRange(location: start, length: (block.text as NSString).length)
            }
            let highlight = ReviewPalette.annotation
            for note in parent.notes where !note.resolved {
                for anchor in note.anchors {
                    guard let range = ranges[anchor.line], anchor.start >= 0, anchor.length > 0, anchor.start + anchor.length <= range.length else { continue }
                    let marked = NSRange(location: range.location + anchor.start, length: anchor.length)
                    content.addAttributes([.backgroundColor: highlight, .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: ReviewPalette.annotationEdge], range: marked)
                }
            }
            view.textStorage?.setAttributedString(content)
        }
        func highlight(in view: NSTextView) {
            guard let manager = view.layoutManager, let storage = view.textStorage else { return }
            manager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: storage.length))
            if let active = parent.activeLine, let range = ranges[active] {
                manager.addTemporaryAttribute(.backgroundColor, value: ReviewPalette.passage, forCharacterRange: range)
                if let word = parent.spokenRange, word.location >= 0, NSMaxRange(word) <= range.length {
                    manager.addTemporaryAttribute(.backgroundColor, value: ReviewPalette.spokenWord, forCharacterRange: NSRange(location: range.location + word.location, length: word.length))
                }
                if lastActive != active { view.scrollRangeToVisible(NSRange(location: range.location, length: min(1, range.length))); lastActive = active }
            } else { lastActive = nil }
        }
        func anchors(for selected: NSRange) -> [Anchor] {
            guard selected.length > 0 else { return [] }
            return parent.document.blocks.compactMap { block in
                guard let range = ranges[block.id], block.kind == .narration else { return nil }
                let overlap = NSIntersectionRange(range, selected)
                guard overlap.length > 0 else { return nil }
                let relative = NSRange(location: overlap.location - range.location, length: overlap.length)
                return Anchor(line: block.id, start: relative.location, length: relative.length, quote: (block.text as NSString).substring(with: relative))
            }
        }
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            let anchors = anchors(for: view.selectedRange())
            DispatchQueue.main.async { self.parent.onSelection(anchors) }
        }
        func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
            let selected = anchors(for: view.selectedRange())
            if !selected.isEmpty {
                let item = NSMenuItem(title: "Add Comment", action: #selector(addComment(_:)), keyEquivalent: "")
                item.target = self; item.representedObject = selected; menu.insertItem(item, at: 0)
            }
            if let block = parent.document.narration.first(where: { block in ranges[block.id].map { NSLocationInRange(charIndex, $0) } ?? false }) {
                let item = NSMenuItem(title: "Read from Here", action: #selector(readHere(_:)), keyEquivalent: "")
                item.target = self; item.representedObject = block.id; menu.insertItem(item, at: 0)
                let relative = charIndex - (ranges[block.id]?.location ?? charIndex)
                if let note = parent.notes.first(where: { !$0.resolved && $0.anchors.contains { $0.line == block.id && relative >= $0.start && relative < $0.start + $0.length } }) {
                    let item = NSMenuItem(title: "Show Comment", action: #selector(showNote(_:)), keyEquivalent: "")
                    item.target = self; item.representedObject = note; menu.insertItem(item, at: 0)
                }
            }
            return menu
        }
        @objc func addComment(_ sender: NSMenuItem) { if let anchors = sender.representedObject as? [Anchor] { parent.onComment(anchors) } }
        @objc func readHere(_ sender: NSMenuItem) { if let line = sender.representedObject as? Int { parent.onPlay(line) } }
        @objc func showNote(_ sender: NSMenuItem) { if let note = sender.representedObject as? ReviewNote { parent.onNote(note) } }
    }
}
