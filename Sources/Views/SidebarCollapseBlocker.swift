// 왼쪽 목록이 접히지 않게 막는 보이지 않는 AppKit 뷰
import AppKit
import SwiftUI

/// 왼쪽 목록 안에 두면, 그 목록을 담은 시스템 분할 화면에서 목록 칸의 접힘을 막고 접혀 있으면 펴며,
/// 제목 줄의 사이드바 접기 단추를 없앤다. SwiftUI 쪽 설정만으로는 끌어서 접히는 동작이 남기 때문이다.
struct SidebarCollapseBlocker: NSViewRepresentable {
    func makeNSView(context: Context) -> BlockerView { BlockerView() }

    func updateNSView(_ view: BlockerView, context: Context) { view.apply() }

    final class BlockerView: NSView {
        /// 시스템이 접힘 허용·접힘 상태를 도로 켜면 바로 되돌리는 관찰자들.
        private var observations: [NSKeyValueObservation] = []
        private weak var guardedController: NSSplitViewController?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // 분할 화면이 완성된 다음 실행 주기에 적용한다.
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }

        func apply() {
            var current: NSView? = self
            while let view = current {
                if let split = view as? NSSplitView, let controller = split.delegate as? NSSplitViewController {
                    for item in controller.splitViewItems where item.behavior == .sidebar {
                        item.canCollapse = false
                        if item.isCollapsed { item.isCollapsed = false }
                    }
                    guardCollapse(of: controller)
                    break
                }
                current = view.superview
            }
            removeToggleButton()
        }

        /// 목록 칸의 접힘 허용(`canCollapse`)과 접힘(`isCollapsed`)을 지켜 보다가, 켜지면 바로 끈다.
        private func guardCollapse(of controller: NSSplitViewController) {
            guard guardedController !== controller else { return }
            guardedController = controller
            observations = []
            for item in controller.splitViewItems where item.behavior == .sidebar {
                observations.append(item.observe(\.canCollapse, options: [.new]) { item, _ in
                    if item.canCollapse { item.canCollapse = false }
                })
                observations.append(item.observe(\.isCollapsed, options: [.new]) { item, _ in
                    if item.isCollapsed { item.isCollapsed = false }
                })
            }
        }

        private func removeToggleButton() {
            guard let toolbar = window?.toolbar else { return }
            for (index, item) in toolbar.items.enumerated().reversed() where item.itemIdentifier == .toggleSidebar {
                toolbar.removeItem(at: index)
            }
        }
    }
}
