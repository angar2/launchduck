// 바깥 변경 반영(설정 파일 폴더·jobs.json·로그 감시)의 단위 테스트. 가짜 감시기·가짜 launchctl·임시 폴더만 쓴다
import Foundation
import Testing
@testable import Launchduck

private struct Sandbox {
    let root: URL
    var paths: AppPaths {
        AppPaths(appDataDirectory: root.appendingPathComponent("data", isDirectory: true),
                 launchAgentsDirectory: root.appendingPathComponent("agents", isDirectory: true))
    }

    /// `createFolders`가 false면 설정 파일 폴더와 앱 데이터 폴더를 만들지 않는다(없는 폴더 시험).
    init(createFolders: Bool = true) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-watch-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if createFolders {
            try FileManager.default.createDirectory(at: paths.launchAgentsDirectory, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: paths.appDataDirectory, withIntermediateDirectories: true)
        }
    }

    func agent(_ label: String, _ plist: [String: Any] = [:]) throws {
        try FileManager.default.createDirectory(at: paths.launchAgentsDirectory, withIntermediateDirectories: true)
        var dict = plist
        dict["Label"] = label
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: paths.launchAgentsDirectory.appendingPathComponent("\(label).plist"))
    }

    func jobsJSON(_ text: String) throws {
        try FileManager.default.createDirectory(at: paths.appDataDirectory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: paths.jobsFile)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

/// 감시 요청을 기록하고, 시험이 변경 알림을 직접 보내는 가짜 감시기.
@MainActor
private final class FakeWatcher: PathWatching {
    var onChange: (@MainActor ([URL]) -> Void)?
    private(set) var watchCalls: [[URL]] = []
    private(set) var stopCount = 0
    var current: [URL] { watchCalls.last ?? [] }

    func watch(_ urls: [URL]) { watchCalls.append(urls) }
    func stop() { stopCount += 1 }
    func fire(_ urls: [URL]) { onChange?(urls) }
}

/// 읽은 횟수를 세고, 읽기를 느리게 만들 수 있는 소스. 실제 `JobSource`에 위임한다.
private final class CountingSource: JobSourcing, @unchecked Sendable {
    private let inner: JobSource
    private let lock = NSLock()
    private var loads = 0
    var delay: Duration = .zero

    init(inner: JobSource) { self.inner = inner }

    var loadCount: Int { lock.withLock { loads } }

    func loadFiles() async -> JobFiles {
        lock.withLock { loads += 1 }
        if delay > .zero { try? await Task.sleep(for: delay) }
        return await inner.loadFiles()
    }

    func loadStatus(labels: [String], detailLabels: Set<String>) async throws -> LaunchdSnapshot {
        try await inner.loadStatus(labels: labels, detailLabels: detailLabels)
    }
}

private func fakeRunner() -> FakeLaunchctlRunner {
    FakeLaunchctlRunner { arguments in
        switch arguments.first {
        case "list": return FakeLaunchctlRunner.ok("PID\tStatus\tLabel\n")
        case "print-disabled": return FakeLaunchctlRunner.ok("disabled services = {\n}\n")
        default: return FakeLaunchctlRunner.fail(113, "Could not find service")
        }
    }
}

/// 조건이 참이 될 때까지 최대 `seconds`초 기다린다.
@MainActor
private func wait(seconds: Double = 5, until condition: @MainActor () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

@MainActor
struct JobStoreWatchTests {
    private static let settle: Duration = .milliseconds(30)

    private func makeStore(_ box: Sandbox, watcher: any PathWatching, source: CountingSource? = nil) -> (JobStore, CountingSource) {
        let reader = LaunchctlStatusReader(runner: fakeRunner(), target: LaunchdTarget(uid: 501))
        let counting = source ?? CountingSource(inner: JobSource(paths: box.paths, reader: reader))
        let store = JobStore(paths: box.paths, source: counting, refreshInterval: .seconds(60),
                             watcher: watcher, externalChangeSettle: Self.settle)
        return (store, counting)
    }

    // MARK: 감시 대상

    @Test func watchesFilesAndTheSelectedJobsLogsOnlyWhileTheWindowIsVisible() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.a", ["StandardOutPath": "/tmp/launchduck-a.log", "StandardErrorPath": "/tmp/launchduck-a.err"])
        try box.agent("test.b", ["StandardOutPath": "/tmp/launchduck-b.log"])
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.a": {"tab": "mine"}, "test.b": {"tab": "mine"}}}"#)
        let watcher = FakeWatcher()
        let (store, _) = makeStore(box, watcher: watcher)
        await store.reload()
        #expect(watcher.watchCalls.isEmpty)

        store.setWindowVisible(true)
        defer { store.setWindowVisible(false) }
        let base = [box.paths.launchAgentsDirectory, box.paths.jobsFile]
        let first = base + [URL(fileURLWithPath: "/tmp/launchduck-a.log"), URL(fileURLWithPath: "/tmp/launchduck-a.err")]
        #expect(await wait { watcher.current == first })

        // 선택을 바꾸면 감시할 로그 파일이 따라 바뀐다.
        store.select("test.b")
        #expect(watcher.current == base + [URL(fileURLWithPath: "/tmp/launchduck-b.log")])

        store.setWindowVisible(false)
        #expect(watcher.stopCount >= 1)
    }

    @Test func tracksTheLogPathEvenWhenTheFilesDoNotExistYet() async throws {
        // 설정 파일 폴더·앱 데이터 폴더·로그가 모두 없어도 감시 대상에 올린다(나중에 생기면 감시기가 알린다).
        let box = try Sandbox(createFolders: false)
        defer { box.cleanUp() }
        let watcher = FakeWatcher()
        let (store, _) = makeStore(box, watcher: watcher)
        store.setWindowVisible(true)
        defer { store.setWindowVisible(false) }
        #expect(await wait { !watcher.watchCalls.isEmpty })
        #expect(watcher.current == [box.paths.launchAgentsDirectory, box.paths.jobsFile])
    }

    // MARK: 변경이 오면 다시 읽기

    @Test func agentFolderEventReloadsTheJobList() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.one")
        let watcher = FakeWatcher()
        let (store, _) = makeStore(box, watcher: watcher)
        store.setWindowVisible(true)
        defer { store.setWindowVisible(false) }
        #expect(await wait { store.jobs.map(\.label) == ["test.one"] })

        try box.agent("test.two")
        watcher.fire([box.paths.launchAgentsDirectory])
        #expect(await wait { store.jobs.map(\.label) == ["test.one", "test.two"] })
        #expect(store.count(in: .others) == 2)

        try FileManager.default.removeItem(at: box.paths.launchAgentsDirectory.appendingPathComponent("test.one.plist"))
        watcher.fire([box.paths.launchAgentsDirectory])
        #expect(await wait { store.jobs.map(\.label) == ["test.two"] })
    }

    @Test func jobsJSONEventReloadsDescriptionAndProject() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.one")
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.one": {"tab": "mine"}}}"#)
        let watcher = FakeWatcher()
        let (store, _) = makeStore(box, watcher: watcher)
        store.setWindowVisible(true)
        defer { store.setWindowVisible(false) }
        #expect(await wait { store.jobs.first?.tab == .mine })

        try box.jobsJSON(#"{"version": 1, "jobs": {"test.one": {"description": "AI가 적음", "project": "Sample", "tab": "mine"}}}"#)
        watcher.fire([box.paths.jobsFile])
        #expect(await wait { store.jobs.first?.description == "AI가 적음" })
        #expect(store.jobs.first?.project == "Sample")
        #expect(store.folders.map(\.title) == ["Sample"])
    }

    /// 앱 데이터 폴더가 없는 채로 켠 뒤 폴더와 `jobs.json`이 생기면, 그 뒤의 바깥 고침도 실제 감시기로 화면에 반영된다.
    @Test func realWatcherFollowsJobsJSONInAFolderCreatedAfterLaunch() async throws {
        let box = try Sandbox(createFolders: false)
        defer { box.cleanUp() }
        try FileManager.default.createDirectory(at: box.paths.launchAgentsDirectory, withIntermediateDirectories: true)
        try box.agent("test.one")
        let (store, _) = makeStore(box, watcher: FSEventsPathWatcher(latency: 0.1))
        store.setWindowVisible(true)
        defer { store.setWindowVisible(false) }
        #expect(await wait { store.jobs.map(\.label) == ["test.one"] })
        try await Task.sleep(for: .milliseconds(800))

        // 폴더와 jobs.json이 새로 생긴다(AI 세션이 처음 쓴다).
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.one": {"description": "처음", "project": "alpha", "tab": "mine"}}}"#)
        #expect(await wait { store.jobs.first?.description == "처음" })

        // 그 뒤 바깥 고침.
        try await Task.sleep(for: .milliseconds(800))
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.one": {"description": "고침", "project": "beta", "tab": "mine"}}}"#)
        #expect(await wait { store.jobs.first?.description == "고침" })
        #expect(store.folders.map(\.title) == ["beta"])
    }

    /// 창이 가려진 사이(감시가 꺼진 사이)에 폴더와 jobs.json이 새로 생기고, 창이 다시 보이면 그 값이 반영되고 그 뒤의 고침도 따라온다.
    @Test func realWatcherCatchesUpAfterTheWindowWasHiddenWhileTheFolderAppeared() async throws {
        let box = try Sandbox(createFolders: false)
        defer { box.cleanUp() }
        try FileManager.default.createDirectory(at: box.paths.launchAgentsDirectory, withIntermediateDirectories: true)
        try box.agent("test.one")
        let (store, _) = makeStore(box, watcher: FSEventsPathWatcher(latency: 0.1))
        store.setWindowVisible(true)
        defer { store.setWindowVisible(false) }
        #expect(await wait { store.jobs.map(\.label) == ["test.one"] })

        store.setWindowVisible(false)
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.one": {"description": "가린 사이", "project": "alpha", "tab": "mine"}}}"#)
        store.setWindowVisible(true)
        #expect(await wait { store.jobs.first?.description == "가린 사이" })

        try await Task.sleep(for: .milliseconds(800))
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.one": {"description": "다시 보인 뒤", "project": "beta", "tab": "mine"}}}"#)
        #expect(await wait { store.jobs.first?.description == "다시 보인 뒤" })
    }

    /// 변경 알림이 빠져도(알림이 하나도 오지 않는 감시기) 주기 갱신이 `jobs.json`의 바깥 변경을 몇 초 안에 화면에 반영한다.
    @Test func periodicRefreshCatchesJobsJSONChangesWhenNoNotificationArrives() async throws {
        let box = try Sandbox(createFolders: false)
        defer { box.cleanUp() }
        try FileManager.default.createDirectory(at: box.paths.launchAgentsDirectory, withIntermediateDirectories: true)
        try box.agent("test.one")
        let reader = LaunchctlStatusReader(runner: fakeRunner(), target: LaunchdTarget(uid: 501))
        let store = JobStore(paths: box.paths, source: JobSource(paths: box.paths, reader: reader),
                             refreshInterval: .milliseconds(100), watcher: FakeWatcher(), externalChangeSettle: Self.settle)
        store.setWindowVisible(true)
        defer { store.setWindowVisible(false) }
        #expect(await wait { store.jobs.map(\.label) == ["test.one"] })

        // 폴더와 jobs.json이 새로 생긴다. 감시기는 아무것도 알리지 않는다.
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.one": {"description": "처음", "project": "alpha", "tab": "mine"}}}"#)
        #expect(await wait { store.jobs.first?.description == "처음" })
        #expect(store.folders.map(\.title) == ["alpha"])

        // 그 뒤 바깥 고침, 같은 크기의 내용으로도 알아챈다.
        try await Task.sleep(for: .milliseconds(50))
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.one": {"description": "고침", "project": "betaa", "tab": "mine"}}}"#)
        #expect(await wait { store.jobs.first?.description == "고침" })

        // 그 외 탭으로 빼는 고침도 반영된다.
        try await Task.sleep(for: .milliseconds(50))
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.one": {"description": "고침", "project": "betaa", "tab": "others"}}}"#)
        #expect(await wait { store.jobs.first?.tab == .others })
    }

    @Test func brokenJSONWrittenFromOutsideSwitchesToReadOnlyAndRecovers() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.one")
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.one": {"description": "처음", "tab": "mine"}}}"#)
        let watcher = FakeWatcher()
        let (store, _) = makeStore(box, watcher: watcher)
        store.setWindowVisible(true)
        defer { store.setWindowVisible(false) }
        #expect(await wait { store.jobs.first?.description == "처음" })

        try box.jobsJSON("{ 깨진")
        watcher.fire([box.paths.jobsFile])
        #expect(await wait { store.isAppDataReadOnly })
        // 깨진 동안에도 마지막으로 읽은 앱 데이터로 보여 준다.
        #expect(store.jobs.first?.description == "처음")

        try box.jobsJSON(#"{"version": 1, "jobs": {"test.one": {"description": "고침", "tab": "mine"}}}"#)
        watcher.fire([box.paths.jobsFile])
        #expect(await wait { !store.isAppDataReadOnly && store.jobs.first?.description == "고침" })
    }

    // MARK: 묶기

    @Test func aBurstOfEventsIsReadOnce() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.one")
        let watcher = FakeWatcher()
        let (store, source) = makeStore(box, watcher: watcher)
        await store.reload()
        let before = source.loadCount

        for _ in 0..<30 { watcher.fire([box.paths.launchAgentsDirectory]) }
        watcher.fire([box.paths.jobsFile])
        store.startWatching() // 감시를 켜 두지 않아도 알림 처리는 같다(켜기·끄기는 창이 한다)
        defer { store.stopWatching() }
        for _ in 0..<30 { watcher.fire([box.paths.launchAgentsDirectory, box.paths.jobsFile]) }
        #expect(await wait { source.loadCount > before })
        try await Task.sleep(for: .milliseconds(300))
        #expect(source.loadCount == before + 1)
    }

    @Test func aChangeThatArrivesWhileReadingTriggersExactlyOneMoreRead() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.one")
        let watcher = FakeWatcher()
        let (store, source) = makeStore(box, watcher: watcher)
        await store.reload()
        let before = source.loadCount
        source.delay = .milliseconds(200)
        store.startWatching()
        defer { store.stopWatching() }

        watcher.fire([box.paths.launchAgentsDirectory])
        #expect(await wait { source.loadCount == before + 1 }) // 첫 읽기가 시작됨(느린 중)
        try box.agent("test.two")
        watcher.fire([box.paths.launchAgentsDirectory]) // 읽는 중에 또 변경
        watcher.fire([box.paths.launchAgentsDirectory])
        #expect(await wait { store.jobs.map(\.label) == ["test.one", "test.two"] })
        try await Task.sleep(for: .milliseconds(500))
        #expect(source.loadCount == before + 2)
    }

    // MARK: 로그

    @Test func logOnlyEventRaisesDetailRevisionWithoutReloading() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let log = box.root.appendingPathComponent("a.log")
        try box.agent("test.a", ["StandardOutPath": log.path])
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.a": {"tab": "mine"}}}"#)
        let watcher = FakeWatcher()
        let (store, source) = makeStore(box, watcher: watcher)
        await store.reload()
        store.startWatching()
        defer { store.stopWatching() }
        let loads = source.loadCount
        let revision = store.detailRevision

        watcher.fire([log])
        #expect(await wait { store.detailRevision > revision })
        try await Task.sleep(for: .milliseconds(150))
        #expect(source.loadCount == loads)
        #expect(store.detailRevision == revision + 1)
    }

    @Test func settingsFileChangeAlsoRaisesDetailRevisionSoTheConfigCardRereads() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.a")
        let watcher = FakeWatcher()
        let (store, _) = makeStore(box, watcher: watcher)
        await store.reload()
        store.startWatching()
        defer { store.stopWatching() }
        let revision = store.detailRevision
        watcher.fire([box.paths.launchAgentsDirectory])
        #expect(await wait { store.detailRevision > revision })
    }

    // MARK: 앱이 명령을 내리는 중, 창이 가려짐

    @Test func eventsDuringACommandWaitUntilTheCommandEnds() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.one")
        let watcher = FakeWatcher()
        let (store, source) = makeStore(box, watcher: watcher)
        await store.reload()
        store.startWatching()
        defer { store.stopWatching() }
        let before = source.loadCount

        store.controlPendingLabels.insert("test.one")
        try box.agent("test.two")
        watcher.fire([box.paths.launchAgentsDirectory])
        try await Task.sleep(for: .milliseconds(300))
        #expect(source.loadCount == before)
        #expect(store.jobs.map(\.label) == ["test.one"])

        store.controlPendingLabels.remove("test.one")
        #expect(await wait { store.jobs.map(\.label) == ["test.one", "test.two"] })
        #expect(source.loadCount == before + 1)
    }

    @Test func hidingTheWindowDropsPendingChangesAndLaterEventsAreStillSafe() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.one")
        let watcher = FakeWatcher()
        let (store, source) = makeStore(box, watcher: watcher)
        store.setWindowVisible(true)
        #expect(await wait { store.jobs.count == 1 })
        let before = source.loadCount

        watcher.fire([box.paths.launchAgentsDirectory])
        store.setWindowVisible(false)
        try await Task.sleep(for: .milliseconds(300))
        #expect(source.loadCount == before)
        #expect(!store.isWatching)

        // 다시 보이면 감시를 다시 켜고 전체를 한 번 읽는다.
        store.setWindowVisible(true)
        defer { store.setWindowVisible(false) }
        #expect(await wait { source.loadCount > before })
        #expect(store.isWatching)
    }

    // MARK: 실제 FSEvents로 끝까지(가짜 launchctl, 임시 폴더)

    @Test func realWatcherPicksUpOutsideChangesEndToEnd() async throws {
        let box = try Sandbox(createFolders: false) // 설정 파일 폴더·앱 데이터 폴더가 처음엔 없다
        defer { box.cleanUp() }
        let log = box.root.appendingPathComponent("logs/a.log") // 로그가 든 폴더도 없다
        let reader = LaunchctlStatusReader(runner: fakeRunner(), target: LaunchdTarget(uid: 501))
        let store = JobStore(
            paths: box.paths, source: JobSource(paths: box.paths, reader: reader), refreshInterval: .seconds(60),
            watcher: FSEventsPathWatcher(latency: 0.1), externalChangeSettle: Self.settle)
        store.setWindowVisible(true)
        defer { store.setWindowVisible(false) }
        #expect(await wait { store.isWatching && store.jobs.isEmpty })
        try await Task.sleep(for: .milliseconds(600)) // 감시 시작 직후의 딸려 오는 이벤트를 지나 보낸다

        // 폴더가 없던 곳에 설정 파일이 생긴다.
        try box.agent("test.a", ["StandardOutPath": log.path])
        #expect(await wait { store.jobs.map(\.label) == ["test.a"] })

        // 앱 데이터 파일이 없던 곳에 AI 세션이 jobs.json을 쓴다.
        try box.jobsJSON(#"{"version": 1, "jobs": {"test.a": {"description": "바깥에서 씀", "project": "Sample", "tab": "mine"}}}"#)
        #expect(await wait { store.jobs.first?.description == "바깥에서 씀" })
        #expect(store.selectedLabel == "test.a")

        // 로그 폴더·파일이 나중에 생기고, 줄이 붙고, 지웠다 다시 만들어도 상세를 다시 읽게 한다.
        let revision = store.detailRevision
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "첫 줄\n".write(to: log, atomically: false, encoding: .utf8)
        #expect(await wait { store.detailRevision > revision })
        let afterCreate = store.detailRevision
        let handle = try FileHandle(forWritingTo: log)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("둘째 줄\n".utf8))
        try handle.close()
        #expect(await wait { store.detailRevision > afterCreate })
        let afterAppend = store.detailRevision
        try FileManager.default.removeItem(at: log)
        try "새 파일\n".write(to: log, atomically: false, encoding: .utf8)
        #expect(await wait { store.detailRevision > afterAppend })

        // 설정 파일을 지우면 목록에서 사라진다.
        try FileManager.default.removeItem(at: box.paths.launchAgentsDirectory.appendingPathComponent("test.a.plist"))
        #expect(await wait { store.jobs.isEmpty })
    }
}
