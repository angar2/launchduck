import SwiftUI

@main
struct LaunchduckApp: App {
    /// 시험 때는 `--app-data-dir`·`--launch-agents-dir` 실행 인자로 폴더를 바꾼다(`AppPaths`).
    @State private var store = JobStore(paths: AppPaths(arguments: CommandLine.arguments))
    /// 자동 업데이트. 앱이 뜰 때 만들어져 하루 한 번 확인을 시작한다.
    @State private var updater = UpdateService()

    var body: some Scene {
        // 저장소 하나를 보는 창 하나만 둔다. 창이 여럿이면 선택·주기 갱신이 서로 엉킨다.
        Window("Launchduck", id: "main") {
            ContentView(store: store)
        }
        .defaultSize(AppInfo.defaultWindowSize)
        // 창을 화면 내용의 최소 크기(`AppInfo.windowMinSize`)보다 작게 줄일 수 없다.
        .windowResizability(.contentMinSize)
        .commands {
            UpdateCommands(updater: updater)
            WorkCommands(store: store)
            // 왼쪽 목록은 접지 않는다. 보기 메뉴의 사이드바 보이기·숨기기 항목과 단축키를 없앤다.
            CommandGroup(replacing: .sidebar) {}
        }
    }
}

/// 메뉴바 `작업` 메뉴. 지금 선택한 작업에 대해 카드 우클릭과 같은 항목을 보여 준다.
private struct WorkCommands: Commands {
    let store: JobStore

    var body: some Commands {
        CommandMenu("작업") {
            Button(JobStore.moveTitle(for: store.selectedJob?.tab ?? store.tab)) {
                guard let label = store.selectedLabel else { return }
                Task { await store.moveToOtherTab(label) }
            }
            .disabled(store.selectedJob == nil)
        }
    }
}

/// 앱 메뉴(Launchduck) 안 "Launchduck 정보" 바로 아래 `업데이트 확인…`.
private struct UpdateCommands: Commands {
    let updater: UpdateService

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("업데이트 확인…") {
                updater.checkForUpdates()
            }
            .disabled(!updater.canCheckForUpdates)
        }
    }
}
