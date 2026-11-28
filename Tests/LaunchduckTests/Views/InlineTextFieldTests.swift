// 제자리 입력칸의 끝내기 규칙(Enter 저장, Esc 취소, 포커스 잃음 저장, 한 번만 알림, 글자 수 제한)의 단위 테스트. 창은 띄우지 않는다
import AppKit
import Testing
@testable import Launchduck

@MainActor
struct InlineTextFieldTests {
    private final class Recorder {
        var results: [String?] = []
    }

    private func make(initial: String = "처음", multiline: Bool = false, maxLength: Int? = nil,
                      suggestions: [String] = []) -> (InlineTextField.Coordinator, NSTextField, Recorder) {
        let recorder = Recorder()
        let view = InlineTextField(initialText: initial, isMultiline: multiline, maxLength: maxLength,
                                   suggestions: suggestions, onFinish: { recorder.results.append($0) })
        let coordinator = view.makeCoordinator()
        let field = NSTextField(string: initial)
        return (coordinator, field, recorder)
    }

    @Test func enterSavesTypedTextOnceEvenWhenFocusLeavesAfterwards() {
        let (coordinator, field, recorder) = make()
        field.stringValue = "고친 글"
        let handled = coordinator.control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
        coordinator.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: field))
        #expect(handled)
        #expect(recorder.results == ["고친 글"])
    }

    @Test func escapeCancelsAndLaterFocusLossDoesNotSave() {
        let (coordinator, field, recorder) = make()
        field.stringValue = "버릴 글"
        let handled = coordinator.control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:)))
        coordinator.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: field))
        #expect(handled)
        #expect(recorder.results.count == 1)
        #expect(recorder.results[0] == nil)
    }

    @Test func losingFocusSaves() {
        let (coordinator, field, recorder) = make()
        field.stringValue = "포커스 잃음"
        coordinator.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: field))
        #expect(recorder.results == ["포커스 잃음"])
    }

    @Test func otherCommandsAreLeftToTheTextView() {
        let (coordinator, field, recorder) = make()
        let handled = coordinator.control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.moveLeft(_:)))
        #expect(!handled)
        #expect(recorder.results.isEmpty)
    }

    @Test func typingBeyondMaxLengthIsCut() {
        let (coordinator, field, _) = make(initial: "", maxLength: 20)
        field.stringValue = String(repeating: "가", count: 25)
        coordinator.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        #expect(field.stringValue.count == 20)
    }

    @Test func suggestionsMatchTypedPrefixCaseInsensitively() {
        let (coordinator, field, _) = make(initial: "", maxLength: 20, suggestions: ["Alpha", "alpine", "Sample"])
        let textView = NSTextView()
        textView.string = "al"
        var index = 0
        let matches = coordinator.control(field, textView: textView, completions: [],
                                          forPartialWordRange: NSRange(location: 0, length: 2), indexOfSelectedItem: &index)
        #expect(matches == ["Alpha", "alpine"])
        textView.string = "Sample"
        let exact = coordinator.control(field, textView: textView, completions: [],
                                        forPartialWordRange: NSRange(location: 0, length: 6), indexOfSelectedItem: &index)
        #expect(exact.isEmpty)
    }
}
