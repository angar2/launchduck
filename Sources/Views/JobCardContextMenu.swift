// 목록 카드의 우클릭 메뉴: 항목 하나짜리 NSMenu를 띄우고 열림·닫힘을 알려 카드를 메뉴가 닫힐 때까지 강조하게 한다
import AppKit
import SwiftUI

/// 카드 뒤에 깔아 두는 보조 뷰. 이 뷰 영역 안의 우클릭을 잡아 메뉴를 띄운다.
///
/// SwiftUI `contextMenu`는 열림·닫힘을 알려 주지 않아 "우클릭한 카드는 메뉴가 닫힐 때까지 강조"를
/// 만들 수 없어서 `NSMenu`를 직접 띄운다. 스크롤·다른 곳 누름·Esc로 닫히는 동작은 `NSMenu`가 맡는다.
struct JobCardContextMenu: NSViewRepresentable {
    /// 메뉴 항목 문구(`내 작업에서 빼기`·`내 작업으로 옮기기`).
    let title: String
    /// 메뉴가 열려 있는 동안 true.
    let onOpenChange: (Bool) -> Void
    /// 항목을 골랐을 때.
    let perform: () -> Void

    func makeNSView(context: Context) -> TrackingView { TrackingView() }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.title = title
        view.onOpenChange = onOpenChange
        view.perform = perform
    }

    static func dismantleNSView(_ view: TrackingView, coordinator: ()) {
        view.stopMonitoring()
    }

    final class TrackingView: NSView, NSMenuDelegate {
        var title = ""
        var onOpenChange: (Bool) -> Void = { _ in }
        var perform: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            // 이 뷰는 SwiftUI 카드 뒤에 있어 우클릭이 직접 오지 않는다. 창의 우클릭을 지켜보다 영역 안이면 가져온다.
            // 로컬 감시 블록은 메인 스레드에서 불리지만 Swift가 그것을 모르므로 `NSEvent`를 안전하지 않은 값으로 감싸 넘긴다.
            monitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
                nonisolated(unsafe) let captured = event
                let handled = MainActor.assumeIsolated {
                    guard let self, self.shouldHandle(captured) else { return false }
                    self.popUpMenu(for: captured)
                    return true
                }
                return handled ? nil : event
            }
        }

        func stopMonitoring() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func shouldHandle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window else { return false }
            return bounds.contains(convert(event.locationInWindow, from: nil))
        }

        private func popUpMenu(for event: NSEvent) {
            let menu = NSMenu()
            menu.delegate = self
            let item = NSMenuItem(title: title, action: #selector(choose), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }

        @objc private func choose() { perform() }

        func menuWillOpen(_ menu: NSMenu) { onOpenChange(true) }
        func menuDidClose(_ menu: NSMenu) { onOpenChange(false) }
    }
}
