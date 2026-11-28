// 제자리 편집용 입력칸: Enter 저장, Esc 취소, 포커스를 잃으면 저장, 열릴 때 포커스
import AppKit
import SwiftUI

/// `NSTextField`를 감싼 제자리 입력칸. SwiftUI `TextField`로는 Shift+Enter 줄바꿈, 열릴 때 전체 선택, 추천 목록을 다루기 어렵다.
///
/// - 여러 줄(`isMultiline`): 내용에 맞춰 높이가 늘고, 커서는 끝에서 시작하며, Shift+Enter가 줄바꿈이다.
/// - 한 줄: 전체 선택된 채 열리고, `maxLength`를 넘는 글자는 잘리며, `suggestions`가 있으면 입력에 맞는 이름을 추천 목록으로 띄운다.
///
/// 끝내는 방법은 셋이고 `onFinish`는 정확히 한 번만 불린다. 저장이면 입력한 글자(다듬기 전 그대로), 취소면 nil.
struct InlineTextField: NSViewRepresentable {
    let initialText: String
    var isMultiline = false
    var maxLength: Int?
    var suggestions: [String] = []
    var fontSize: CGFloat = 12
    let onFinish: (String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: initialText)
        field.delegate = context.coordinator
        field.font = .systemFont(ofSize: fontSize)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = !isMultiline
        field.cell?.wraps = isMultiline
        field.cell?.isScrollable = !isMultiline
        field.lineBreakMode = isMultiline ? .byWordWrapping : .byClipping
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // 창에 붙은 뒤에 포커스를 줘야 한다.
        DispatchQueue.main.async { [weak field, coordinator = context.coordinator] in
            guard let field, let window = field.window else { return }
            window.makeFirstResponder(field)
            coordinator.watchOutsideClicks(of: field)
            guard let editor = field.currentEditor() else { return }
            if isMultiline {
                editor.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
            } else {
                editor.selectAll(nil)
            }
        }
        return field
    }

    /// 편집 중에는 글자를 건드리지 않는다. 주기 갱신이 입력을 끊지 않게 한다.
    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleNSView(_ field: NSTextField, coordinator: Coordinator) {
        coordinator.stopWatchingClicks()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSTextField, context: Context) -> CGSize? {
        if isMultiline {
            let width = max(proposal.width ?? 300, 40)
            field.preferredMaxLayoutWidth = width
            let height = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height
            return CGSize(width: width, height: ceil(height ?? 18))
        }
        // 한 줄은 글자 폭에 맞추되 너무 좁거나 넓지 않게 한다.
        let text = field.stringValue.isEmpty ? "미분류" : field.stringValue
        let measured = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: fontSize)]).width
        let limit = proposal.width ?? 300
        return CGSize(width: min(max(measured + 14, 56), limit), height: ceil(fontSize * 1.35))
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: InlineTextField
        private var finished = false
        private var clickMonitor: Any?

        init(_ parent: InlineTextField) { self.parent = parent }

        private func finish(_ field: NSTextField?, save: Bool) {
            guard !finished else { return }
            finished = true
            stopWatchingClicks()
            parent.onFinish(save ? field?.stringValue : nil)
        }

        /// 입력칸 밖을 누르면 저장한다. 글자를 받지 않는 곳(빈 바탕·카드)을 눌러도 포커스가 옮겨 가지 않아
        /// `controlTextDidEndEditing`이 오지 않으므로, 창의 마우스 누름을 지켜보다 입력칸 밖이면 직접 끝낸다.
        /// 추천 목록 창처럼 다른 창을 누른 것은 건드리지 않는다.
        func watchOutsideClicks(of field: NSTextField) {
            guard clickMonitor == nil, !finished else { return }
            clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak field] event in
                nonisolated(unsafe) let captured = event
                MainActor.assumeIsolated {
                    guard let self, let field, let window = field.window, captured.window === window else { return }
                    let point = field.convert(captured.locationInWindow, from: nil)
                    if !field.bounds.contains(point) { self.finish(field, save: true) }
                }
                return event
            }
        }

        func stopWatchingClicks() {
            if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
            clickMonitor = nil
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            if let max = parent.maxLength, field.stringValue.count > max {
                field.stringValue = String(field.stringValue.prefix(max))
            }
            if parent.isMultiline {
                field.invalidateIntrinsicContentSize()
            } else if !parent.suggestions.isEmpty, !field.stringValue.isEmpty {
                field.currentEditor()?.complete(nil)
            }
        }

        /// 다른 곳을 누르면 저장한다. Enter·Esc로 끝난 뒤에 오는 같은 알림은 `finished`가 막는다.
        func controlTextDidEndEditing(_ notification: Notification) {
            finish(notification.object as? NSTextField, save: true)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let field = control as? NSTextField
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                if parent.isMultiline, NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                    control.invalidateIntrinsicContentSize()
                    return true
                }
                finish(field, save: true)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                finish(field, save: false)
                return true
            default:
                return false
            }
        }

        /// 입력한 글자로 시작하는 기존 프로젝트 이름(대소문자 무시).
        func control(_ control: NSControl, textView: NSTextView, completions words: [String],
                     forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String] {
            let typed = (textView.string as NSString).substring(with: charRange)
            index.pointee = -1
            return parent.suggestions.filter { $0.range(of: typed, options: [.caseInsensitive, .anchored]) != nil && $0 != typed }
        }
    }
}
