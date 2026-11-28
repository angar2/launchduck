// 창이 화면에 보이는지(가려짐·최소화·숨김이 아닌지)를 알려 주는 보이지 않는 AppKit 뷰
import AppKit
import SwiftUI

/// 창이 보이면 true, 가려지거나 최소화되거나 앱이 숨겨지거나 창이 닫히면 false를 넘긴다.
/// 값이 바뀔 때만 부른다. 2초 주기 갱신을 켜고 끄는 데 쓴다.
struct WindowVisibilityReader: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> VisibilityView {
        let view = VisibilityView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: VisibilityView, context: Context) {
        view.onChange = onChange
    }

    final class VisibilityView: NSView {
        var onChange: ((Bool) -> Void)?
        private var observers: [NSObjectProtocol] = []
        private var lastReported: Bool?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            if let window {
                let names: [Notification.Name] = [
                    NSWindow.didChangeOcclusionStateNotification,
                    NSWindow.didMiniaturizeNotification,
                    NSWindow.didDeminiaturizeNotification,
                    NSWindow.willCloseNotification,
                ]
                for name in names {
                    observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] note in
                        let closing = note.name == NSWindow.willCloseNotification
                        MainActor.assumeIsolated { self?.evaluate(closing: closing) }
                    })
                }
            }
            evaluate(closing: false)
        }

        private func evaluate(closing: Bool) {
            let visible: Bool
            if let window, !closing {
                visible = window.occlusionState.contains(.visible) && !window.isMiniaturized
            } else {
                visible = false
            }
            guard visible != lastReported else { return }
            lastReported = visible
            onChange?(visible)
        }
    }
}
