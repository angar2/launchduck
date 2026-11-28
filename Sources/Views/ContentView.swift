import SwiftUI

/// 루트 화면: 제목 줄(앱 이름 + 탭 선택기), 왼쪽 목록(처음 폭 270, 끌어서 조절), 오른쪽 상세, 아래 알림.
struct ContentView: View {
    let store: JobStore
    /// 창 가로 폭. 왼쪽 목록 최대 폭(창 폭의 50%)을 구하는 데 쓴다.
    @State private var windowWidth = AppInfo.defaultWindowSize.width
    /// 왼쪽 목록은 늘 펼쳐 둔다. 시스템이 접으려 해도 이 값으로 되돌린다.
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: Binding(get: { columnVisibility }, set: { _ in columnVisibility = .all })) {
            JobListView(store: store)
                .background { SidebarCollapseBlocker() }
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(
                    min: AppInfo.sidebarMinWidth,
                    ideal: AppInfo.sidebarWidth,
                    max: AppInfo.sidebarMaxWidth(windowWidth: windowWidth)
                )
        } detail: {
            DetailView(store: store)
        }
        .frame(minWidth: AppInfo.windowMinSize.width, minHeight: AppInfo.windowMinSize.height - AppInfo.windowChromeHeight)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { windowWidth = $0 }
        .toolbar(removing: .sidebarToggle)
        // 시스템 창 제목은 탭 뒤에 붙으므로 숨기고, 앱 이름을 탭 앞에 둔다.
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Text("Launchduck")
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.trailing, 6)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .navigation) {
                TabPicker(store: store)
            }
        }
        .overlay(alignment: .bottom) {
            ToastOverlay(toast: store.toast)
        }
        .background {
            WindowVisibilityReader { store.setWindowVisible($0) }
        }
    }
}

/// 제목 줄 탭 분할 선택기: `내 작업 N` · `그 외 N`.
private struct TabPicker: View {
    let store: JobStore

    var body: some View {
        Picker("", selection: Binding(get: { store.tab }, set: { store.selectTab($0) })) {
            Text("내 작업 \(store.count(in: .mine))").tag(JobTab.mine)
            Text("그 외 \(store.count(in: .others))").tag(JobTab.others)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}
