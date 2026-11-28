// 화면이 보는 단 하나의 상태(작업 목록·탭·선택·폴더 접힘·알림)와 창이 보일 때의 2초 주기 갱신
import Foundation
import Observation

/// 작업 저장소. 설정 파일 + launchd 상태 + 앱 데이터를 Label로 합친 작업 목록을 갖는다.
///
/// 읽기는 두 가지다.
/// - `reload()`: 설정 파일·`jobs.json`·상태를 모두 읽는다. 창이 다시 보일 때 부른다.
/// - `refreshStatus()`: `launchctl` 상태만 다시 읽는다. 창이 보이는 동안 2초마다 부른다.
///
/// 기능별로 `JobStore+...swift` 확장 파일로 나눠 더한다:
/// - 조작과 일정 저장: `JobStore+Control.swift`, `JobStore+Schedule.swift`. 명령을 내린 뒤 `await refreshStatus()`로 바로 다시 읽고, 실패하면 `showToast(_:)`에 오류 문장을 넘긴다.
/// - 앱 데이터 쓰기: `isAppDataReadOnly`면 쓰지 않는다. 쓴 뒤 `await reload()`.
/// - 탭 이동(`JobStore+Move.swift`): `moveToOtherTab(_:)`가 `tab` 칸을 쓴다. 보던 작업이 탭에서 빠지면 `rebuild()`가 화면 순서상 다음(없으면 이전) 작업을 선택한다.
/// - 바깥 변경 감시(`JobStore+Watch.swift`): 창이 보이는 동안 설정 파일 폴더·`jobs.json`·선택한 작업의 로그를 감시한다. 변경이 오면 묶어서 `await reload()`하고, 상세는 `detailRevision`이 오르면 다시 읽는다.
/// - 알림이 빠졌을 때의 보완: 2초 주기 갱신이 `jobs.json`과 설정 파일 폴더의 수정 시각·크기를 같이 보고, 마지막으로 읽은 뒤 달라졌으면 알림 없이도 `reload()`한다(`filesChangedSinceLastRead()`).
@MainActor
@Observable
final class JobStore {
    static let defaultRefreshInterval: Duration = .seconds(2)
    static let toastDuration: Duration = .milliseconds(2400)
    static let corruptAppDataMessage = ToastMessage.corruptAppData

    /// 화면 아래에 잠깐 뜨는 알림 한 줄.
    struct Toast: Identifiable, Equatable {
        let id: UUID
        let text: String
    }

    let paths: AppPaths

    /// 설정 파일 폴더에서 읽은 모든 작업(Label 순).
    private(set) var jobs: [Job] = []
    private(set) var tab: JobTab = .mine
    private(set) var selectedLabel: String?
    private(set) var collapsedFolderIDs: Set<String> = []
    /// `jobs.json`이 깨져 있어 앱 데이터를 쓰지 않는 중인가.
    private(set) var isAppDataReadOnly = false
    private(set) var toast: Toast?
    /// 켜기·끄기·실행·다시 시작 명령이 나가 있는 작업의 Label(`JobStore+Control.swift`). 이 동안 그 작업의 스위치·단추를 막는다.
    var controlPendingLabels: Set<String> = []
    /// 바깥 변경(설정 파일·로그)으로 상세의 설정·로그를 다시 읽어야 할 때마다 오르는 번호(`JobStore+Watch.swift`). 상세 화면이 다시 읽기 열쇠로 쓴다.
    var detailRevision = 0

    @ObservationIgnored let controller: any JobControlling
    @ObservationIgnored private let source: any JobSourcing
    @ObservationIgnored private let refreshInterval: Duration
    // 바깥 변경 감시(`JobStore+Watch.swift`). 확장 파일은 저장 속성을 가질 수 없어 여기에 둔다.
    @ObservationIgnored let watcher: any PathWatching
    @ObservationIgnored let externalChangeSettle: Duration
    @ObservationIgnored var isWatching = false
    @ObservationIgnored var watchedTargets: [URL] = []
    @ObservationIgnored var externalTask: Task<Void, Never>?
    @ObservationIgnored var pendingReload = false
    @ObservationIgnored var pendingDetail = false
    @ObservationIgnored private var files: JobFiles?
    /// 마지막 `reload()`가 시작될 때의 `jobs.json`·설정 파일 폴더 모습. 주기 갱신이 바깥 변경을 알림 없이 알아채는 데 쓴다.
    @ObservationIgnored private var fileStamp: FileStamp?
    /// 마지막으로 읽는 데 성공한 앱 데이터. 깨진 동안에는 이것을 계속 쓴다.
    @ObservationIgnored private var appData: AppData = .empty
    @ObservationIgnored private var snapshot: LaunchdSnapshot?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    // 읽기가 겹쳐도 늦게 시작한 쪽 결과가 이기도록 번호표를 쓴다.
    @ObservationIgnored private var fileTicket = 0
    @ObservationIgnored private var appliedFileTicket = 0
    @ObservationIgnored private var statusTicket = 0
    @ObservationIgnored private var appliedStatusTicket = 0

    init(paths: AppPaths, source: (any JobSourcing)? = nil, controller: (any JobControlling)? = nil,
         refreshInterval: Duration = JobStore.defaultRefreshInterval,
         watcher: (any PathWatching)? = nil,
         externalChangeSettle: Duration = JobStore.defaultExternalChangeSettle) {
        self.paths = paths
        self.source = source ?? JobSource(paths: paths)
        self.controller = controller ?? LaunchctlJobController()
        self.refreshInterval = refreshInterval
        self.watcher = watcher ?? FSEventsPathWatcher()
        self.externalChangeSettle = externalChangeSettle
    }

    // MARK: 화면이 보는 값

    func jobs(in tab: JobTab) -> [Job] { JobListLayout.jobs(in: tab, from: jobs) }

    /// 탭 선택기의 작업 수.
    func count(in tab: JobTab) -> Int { jobs.reduce(0) { $0 + ($1.tab == tab ? 1 : 0) } }

    /// 내 작업 탭의 프로젝트 폴더.
    var folders: [JobFolder] { JobListLayout.folders(of: jobs) }

    /// 지금 탭의 화면 순서.
    var visualOrder: [Job] { JobListLayout.visualOrder(of: tab, in: jobs) }

    var selectedJob: Job? {
        guard let selectedLabel else { return nil }
        return jobs.first { $0.label == selectedLabel }
    }

    func isCollapsed(_ folder: JobFolder) -> Bool { collapsedFolderIDs.contains(folder.id) }

    /// 창이 보여 주기적으로 다시 읽는 중인가.
    var isPolling: Bool { pollTask != nil }

    // MARK: 화면 조작(선택·탭·폴더)

    func select(_ label: String) {
        guard label != selectedLabel, visualOrder.contains(where: { $0.label == label }) else { return }
        selectedLabel = label
        refreshWatchTargets()
        refreshStatusSoon()
    }

    /// 탭을 바꾸면 그 탭 화면 순서의 맨 위 작업을 선택한다.
    func selectTab(_ newTab: JobTab) {
        guard newTab != tab else { return }
        tab = newTab
        selectedLabel = visualOrder.first?.label
        refreshWatchTargets()
        refreshStatusSoon()
    }

    func toggleFolder(_ folder: JobFolder) {
        if collapsedFolderIDs.contains(folder.id) {
            collapsedFolderIDs.remove(folder.id)
        } else {
            collapsedFolderIDs.insert(folder.id)
        }
    }

    /// 폴더를 펼친다. 프로젝트를 바꿔 작업이 접힌 폴더로 옮겨 갔을 때 보이게 한다.
    func expandFolder(id: String) {
        collapsedFolderIDs.remove(id)
    }

    func showToast(_ text: String) {
        let next = Toast(id: UUID(), text: text)
        toast = next
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: Self.toastDuration)
            guard !Task.isCancelled, let self, self.toast?.id == next.id else { return }
            self.toast = nil
        }
    }

    // MARK: 창 보임과 주기 갱신

    /// 창이 보이면 한 번 다 읽고 주기마다 상태를 다시 읽는다. 가려지거나 최소화되면 멈춘다.
    func setWindowVisible(_ visible: Bool) {
        if visible {
            guard pollTask == nil else { return }
            pollTask = Task { [weak self, refreshInterval] in
                await self?.reload()
                while !Task.isCancelled {
                    try? await Task.sleep(for: refreshInterval)
                    guard !Task.isCancelled, let self else { return }
                    if self.filesChangedSinceLastRead() {
                        await self.reload()
                        self.detailRevision += 1
                    } else {
                        await self.refreshStatus()
                    }
                }
            }
            startWatching()
        } else {
            pollTask?.cancel()
            pollTask = nil
            stopWatching()
        }
    }

    // MARK: 읽기

    /// 설정 파일·`jobs.json`·상태를 모두 읽고 한 번에 반영한다.
    func reload() async {
        // 읽는 도중에 생긴 변경을 놓치지 않도록 읽기 전에 모습을 적어 둔다.
        fileStamp = FileStamp.current(of: paths)
        fileTicket += 1
        statusTicket += 1
        let (myFileTicket, myStatusTicket) = (fileTicket, statusTicket)
        let loaded = await source.loadFiles()
        let status = await readStatus(of: loaded.scan.jobs)
        if myFileTicket > appliedFileTicket {
            appliedFileTicket = myFileTicket
            apply(loaded)
        }
        if myStatusTicket > appliedStatusTicket, let status {
            appliedStatusTicket = myStatusTicket
            snapshot = status
        }
        rebuild()
    }

    /// 마지막으로 읽은 뒤 `jobs.json`이나 설정 파일 폴더가 달라졌는가. 변경 알림이 빠졌을 때를 위한 보완이다.
    private func filesChangedSinceLastRead() -> Bool {
        guard let fileStamp else { return false }
        return FileStamp.current(of: paths) != fileStamp
    }

    /// `launchctl` 상태만 다시 읽는다. 아직 파일을 읽지 않았으면 모두 읽는다.
    func refreshStatus() async {
        guard let files else {
            await reload()
            return
        }
        statusTicket += 1
        let myTicket = statusTicket
        guard let status = await readStatus(of: files.scan.jobs), myTicket > appliedStatusTicket else { return }
        appliedStatusTicket = myTicket
        snapshot = status
        rebuild()
    }

    /// `list` 한 번 + `print-disabled` 한 번 + 로그인 시 작업과 선택한 작업만 `print`.
    /// 읽기에 실패하면 nil이고, 화면은 마지막으로 읽은 상태를 그대로 둔다.
    private func readStatus(of definitions: [JobDefinition]) async -> LaunchdSnapshot? {
        var detailLabels = Set(definitions.filter { $0.schedule.kind == .atLogin }.map(\.label))
        if let selectedLabel { detailLabels.insert(selectedLabel) }
        return try? await source.loadStatus(labels: definitions.map(\.label), detailLabels: detailLabels)
    }

    private func refreshStatusSoon() {
        guard isPolling else { return }
        Task { await refreshStatus() }
    }

    private func apply(_ loaded: JobFiles) {
        files = loaded
        switch loaded.appData {
        case .missing:
            appData = .empty
            isAppDataReadOnly = false
        case .loaded(let data):
            appData = data
            isAppDataReadOnly = false
        case .corrupt:
            // 깨짐이 이어지는 동안에는 알림을 다시 띄우지 않는다.
            if !isAppDataReadOnly { showToast(Self.corruptAppDataMessage) }
            isAppDataReadOnly = true
        }
    }

    /// 방금 쓴 앱 데이터를 곧바로 화면에 반영한다. 뒤이은 `reload()`가 늦어도 옛 값이 비치지 않게 한다.
    func adopt(appData written: AppData) {
        appData = written
        isAppDataReadOnly = false
        rebuild()
    }

    /// 세 층을 Label로 합쳐 작업 목록을 다시 만들고 선택을 맞춘다.
    private func rebuild() {
        guard let files else { return }
        let previousOrder = visualOrder.map(\.label)
        let rebuilt = files.scan.jobs.map { definition in
            let label = definition.label
            return Job(
                definition: definition,
                appData: appData.jobs[label],
                isDisabled: snapshot?.isDisabled(label) ?? false,
                runtime: snapshot?.runtime(for: label) ?? .notLoaded,
                detail: snapshot?.details[label])
        }
        if rebuilt != jobs { jobs = rebuilt }
        let order = visualOrder.map(\.label)
        // 앱을 열 때(아직 선택이 없을 때)는 지금 탭(처음엔 내 작업) 화면 순서의 맨 위를 고른다.
        if selectedLabel == nil {
            selectedLabel = order.first
        } else if let selectedLabel, !order.contains(selectedLabel) {
            self.selectedLabel = JobListLayout.replacement(for: selectedLabel, previousOrder: previousOrder, currentOrder: order)
        }
        // 선택이 바뀌었거나 로그 경로가 바뀌었으면 감시할 로그 파일을 맞춘다.
        refreshWatchTargets()
    }
}

/// `jobs.json`과 설정 파일 폴더의 수정 시각·크기(없으면 nil). 같으면 바깥에서 고치지 않은 것으로 본다.
private struct FileStamp: Equatable {
    struct Entry: Equatable {
        var modified: Date?
        var size: Int?
    }

    var jobsFile: Entry?
    var launchAgentsDirectory: Entry?

    static func current(of paths: AppPaths) -> FileStamp {
        FileStamp(jobsFile: entry(at: paths.jobsFile), launchAgentsDirectory: entry(at: paths.launchAgentsDirectory))
    }

    private static func entry(at url: URL) -> Entry? {
        guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { return nil }
        return Entry(modified: values.contentModificationDate, size: values.fileSize)
    }
}
