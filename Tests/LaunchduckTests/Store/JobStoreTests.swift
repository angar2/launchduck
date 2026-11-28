// 작업 저장소(합치기·읽기 전용·선택 규칙·주기 갱신)의 단위 테스트. 임시 폴더와 가짜 launchctl만 쓴다
import Foundation
import Testing
@testable import Launchduck

/// 임시 설정 파일 폴더와 앱 데이터 폴더.
private struct Sandbox {
    let root: URL
    var paths: AppPaths {
        AppPaths(appDataDirectory: root.appendingPathComponent("data", isDirectory: true),
                 launchAgentsDirectory: root.appendingPathComponent("agents", isDirectory: true))
    }

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("agents"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("data"), withIntermediateDirectories: true)
    }

    func agent(_ label: String, _ plist: [String: Any] = [:]) throws {
        var dict = plist
        dict["Label"] = label
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: paths.launchAgentsDirectory.appendingPathComponent("\(label).plist"))
    }

    func removeAgent(_ label: String) throws {
        try FileManager.default.removeItem(at: paths.launchAgentsDirectory.appendingPathComponent("\(label).plist"))
    }

    func jobsJSON(_ text: String) throws {
        try Data(text.utf8).write(to: paths.jobsFile)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

/// `list`·`print-disabled`·`print`에 정해 둔 글자를 돌려주는 가짜 실행기.
private func fakeRunner(
    list: String = "PID\tStatus\tLabel\n",
    disabled: String = "disabled services = {\n}\n",
    prints: [String: String] = [:]
) -> FakeLaunchctlRunner {
    FakeLaunchctlRunner { arguments in
        switch arguments.first {
        case "list": return FakeLaunchctlRunner.ok(list)
        case "print-disabled": return FakeLaunchctlRunner.ok(disabled)
        case "print":
            let label = arguments[1].split(separator: "/").last.map(String.init) ?? ""
            if let text = prints[label] { return FakeLaunchctlRunner.ok(text) }
            return FakeLaunchctlRunner.fail(113, "Could not find service")
        default: return FakeLaunchctlRunner.fail(1, "unexpected")
        }
    }
}

@MainActor
struct JobStoreTests {
    private func makeStore(_ sandbox: Sandbox, runner: FakeLaunchctlRunner = fakeRunner(),
                           interval: Duration = .seconds(60)) -> JobStore {
        let reader = LaunchctlStatusReader(runner: runner, target: LaunchdTarget(uid: 501))
        return JobStore(paths: sandbox.paths, source: JobSource(paths: sandbox.paths, reader: reader), refreshInterval: interval)
    }

    // MARK: 합치기

    @Test func mergesFilesAppDataAndStatus() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.daily", ["StartCalendarInterval": ["Hour": 7, "Minute": 0]])
        try box.agent("test.every", ["StartInterval": 1800])
        try box.agent("test.alive", ["KeepAlive": true])
        try box.agent("com.vendor.helper", ["Program": "/Applications/VendorA.app/Contents/MacOS/helper", "StartInterval": 3600])
        try box.jobsJSON("""
        {"version": 1, "jobs": {
          "test.daily": {"description": "매일 정리", "project": "Sample", "tab": "mine"},
          "test.every": {"project": "Alpha", "tab": "mine"},
          "test.alive": {"tab": "mine"},
          "test.gone": {"description": "사라진 작업", "tab": "mine"}
        }}
        """)
        let runner = fakeRunner(list: "PID\tStatus\tLabel\n812\t0\ttest.alive\n-\t0\ttest.daily\n-\t1\ttest.every\n")
        let store = makeStore(box, runner: runner)
        await store.reload()

        #expect(store.count(in: .mine) == 3)
        #expect(store.count(in: .others) == 1)
        #expect(store.folders.map(\.title) == ["Alpha", "Sample", "미분류"])
        #expect(!store.jobs.contains { $0.label == "test.gone" })
        let byLabel = Dictionary(uniqueKeysWithValues: store.jobs.map { ($0.label, $0) })
        #expect(byLabel["test.daily"]?.cardSubtitle == "매일 정리")
        #expect(byLabel["test.daily"]?.cardScheduleText == "매일 오전 7:00")
        #expect(byLabel["test.daily"]?.status == .waiting)
        #expect(byLabel["test.every"]?.status == .failed(exitCode: 1))
        #expect(byLabel["test.alive"]?.status == .running(pid: 812))
        #expect(byLabel["test.alive"]?.cardScheduleText == nil)
        #expect(byLabel["com.vendor.helper"]?.tab == .others)
        #expect(byLabel["com.vendor.helper"]?.cardSubtitle == "VendorA.app")
        #expect(byLabel["com.vendor.helper"]?.status == .off)
        #expect(!store.isAppDataReadOnly)
    }

    @Test func loginJobsAreReadWithPrintSoTheyCanComplete() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.login.once", ["RunAtLoad": true])
        try box.agent("test.login.fresh", ["RunAtLoad": true])
        try box.jobsJSON(#"{"jobs": {"test.login.once": {"tab": "mine"}, "test.login.fresh": {"tab": "mine"}}}"#)
        let runner = fakeRunner(
            list: "PID\tStatus\tLabel\n-\t0\ttest.login.once\n-\t0\ttest.login.fresh\n",
            prints: [
                "test.login.once": "gui/501/test.login.once = {\n\tstate = not running\n\truns = 1\n\tlast exit code = 0\n}\n",
                "test.login.fresh": "gui/501/test.login.fresh = {\n\tstate = not running\n\truns = 0\n\tlast exit code = (never exited)\n}\n",
            ])
        let store = makeStore(box, runner: runner)
        await store.reload()

        let byLabel = Dictionary(uniqueKeysWithValues: store.jobs.map { ($0.label, $0) })
        #expect(byLabel["test.login.once"]?.status == .completed)
        #expect(byLabel["test.login.fresh"]?.status == .waiting)
        let printed = Set(runner.calls.filter { $0.first == "print" }.map { $0[1] })
        #expect(printed == ["gui/501/test.login.once", "gui/501/test.login.fresh"])
    }

    @Test func disabledJobIsOff() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.daily", ["StartCalendarInterval": ["Hour": 3, "Minute": 17]])
        let runner = fakeRunner(
            list: "PID\tStatus\tLabel\n-\t0\ttest.daily\n",
            disabled: "disabled services = {\n\t\"test.daily\" => disabled\n}\n")
        let store = makeStore(box, runner: runner)
        await store.reload()
        #expect(store.jobs.first?.status == .off)
        #expect(store.jobs.first?.isDisabled == true)
    }

    // MARK: 앱 데이터 없음·깨짐

    @Test func missingAppDataPutsEverythingInOthers() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.a")
        try box.agent("test.b")
        let store = makeStore(box)
        await store.reload()
        #expect(store.count(in: .mine) == 0)
        #expect(store.count(in: .others) == 2)
        #expect(!store.isAppDataReadOnly)
        #expect(store.toast == nil)
        #expect(!FileManager.default.fileExists(atPath: box.paths.jobsFile.path))
    }

    @Test func corruptAppDataIsReadOnlyWithOneToast() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("test.a")
        try box.agent("test.b")
        try box.jobsJSON(#"{"jobs": {"test.a": {"tab": "mine"}"#)
        let store = makeStore(box)
        await store.reload()

        #expect(store.isAppDataReadOnly)
        #expect(store.jobs.map(\.label) == ["test.a", "test.b"])
        let first = try #require(store.toast)
        #expect(first.text == JobStore.corruptAppDataMessage)

        // 깨짐이 이어지면 알림을 다시 띄우지 않는다.
        await store.reload()
        #expect(store.toast?.id == first.id)

        // 고쳐지면 읽기 전용이 풀린다.
        try box.jobsJSON(#"{"jobs": {"test.a": {"tab": "mine"}}}"#)
        await store.reload()
        #expect(!store.isAppDataReadOnly)
        #expect(store.count(in: .mine) == 1)

        // 다시 깨지면 마지막으로 읽은 앱 데이터를 그대로 쓰고 알림을 다시 띄운다.
        try box.jobsJSON("not json")
        await store.reload()
        #expect(store.isAppDataReadOnly)
        #expect(store.count(in: .mine) == 1)
        #expect(store.toast != nil && store.toast?.id != first.id)
    }

    // MARK: 선택 규칙

    @Test func selectionFollowsOpenTabSwitchAndDisappearance() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        for label in ["m.one", "m.two", "m.three", "o.one", "o.two"] { try box.agent(label) }
        try box.jobsJSON("""
        {"jobs": {
          "m.one": {"tab": "mine", "project": "zeta"},
          "m.two": {"tab": "mine", "project": "alpha"},
          "m.three": {"tab": "mine", "project": "alpha"}
        }}
        """)
        let store = makeStore(box)
        await store.reload()

        // 앱을 열면 내 작업 화면 순서(alpha: m.three, m.two → zeta: m.one)의 맨 위
        #expect(store.tab == .mine)
        #expect(store.visualOrder.map(\.label) == ["m.three", "m.two", "m.one"])
        #expect(store.selectedLabel == "m.three")

        // 탭을 바꾸면 그 탭의 맨 위
        store.selectTab(.others)
        #expect(store.selectedLabel == "o.one")
        store.selectTab(.mine)
        #expect(store.selectedLabel == "m.three")

        // 다른 탭의 작업은 고르지 않는다
        store.select("o.two")
        #expect(store.selectedLabel == "m.three")

        // 선택한 작업이 사라지면 화면 순서상 다음 작업
        store.select("m.two")
        try box.removeAgent("m.two")
        await store.reload()
        #expect(store.selectedLabel == "m.one")

        // 마지막 작업이 사라지면 이전 작업
        try box.removeAgent("m.one")
        await store.reload()
        #expect(store.selectedLabel == "m.three")

        // 탭이 비면 선택 없음
        try box.removeAgent("m.three")
        await store.reload()
        #expect(store.selectedLabel == nil)
        #expect(store.folders.isEmpty)
    }

    @Test func emptyMineTabStartsWithNoSelection() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("o.one")
        let store = makeStore(box)
        await store.reload()
        #expect(store.selectedLabel == nil)
        store.selectTab(.others)
        #expect(store.selectedLabel == "o.one")
    }

    @Test func selectedJobIsReadWithPrint() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("m.one", ["StartInterval": 600])
        try box.jobsJSON(#"{"jobs": {"m.one": {"tab": "mine"}}}"#)
        let runner = fakeRunner(
            list: "PID\tStatus\tLabel\n-\t0\tm.one\n",
            prints: ["m.one": "gui/501/m.one = {\n\tstate = not running\n\truns = 4\n\tlast exit code = 0\n}\n"])
        let store = makeStore(box, runner: runner)
        await store.reload()
        #expect(store.selectedLabel == "m.one")
        await store.refreshStatus()
        #expect(store.selectedJob?.detail?.runs == 4)
    }

    @Test func foldersCollapseAndExpand() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("m.one")
        try box.jobsJSON(#"{"jobs": {"m.one": {"tab": "mine", "project": "p"}}}"#)
        let store = makeStore(box)
        await store.reload()
        let folder = try #require(store.folders.first)
        #expect(!store.isCollapsed(folder))
        store.toggleFolder(folder)
        #expect(store.isCollapsed(folder))
        store.toggleFolder(folder)
        #expect(!store.isCollapsed(folder))
    }

    // MARK: 주기 갱신

    @Test func pollsWhileVisibleAndStopsWhenHidden() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("m.one")
        let runner = fakeRunner()
        let store = makeStore(box, runner: runner, interval: .milliseconds(40))
        func listCalls() -> Int { runner.calls.filter { $0.first == "list" }.count }

        #expect(listCalls() == 0)
        store.setWindowVisible(true)
        #expect(store.isPolling)
        try await Task.sleep(for: .milliseconds(400))
        let whileVisible = listCalls()
        #expect(whileVisible >= 3)
        #expect(store.jobs.count == 1)

        store.setWindowVisible(false)
        #expect(!store.isPolling)
        try await Task.sleep(for: .milliseconds(50))
        let afterHide = listCalls()
        try await Task.sleep(for: .milliseconds(300))
        #expect(listCalls() == afterHide)
    }

    @Test func statusChangesShowUpOnNextRefresh() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("m.one", ["StartInterval": 600])
        let state = LockedText("PID\tStatus\tLabel\n-\t0\tm.one\n")
        let runner = FakeLaunchctlRunner { arguments in
            switch arguments.first {
            case "list": return FakeLaunchctlRunner.ok(state.value)
            case "print-disabled": return FakeLaunchctlRunner.ok("disabled services = {\n}\n")
            default: return FakeLaunchctlRunner.fail(113, "Could not find service")
            }
        }
        let store = makeStore(box, runner: runner)
        await store.reload()
        #expect(store.jobs.first?.status == .waiting)
        state.value = "PID\tStatus\tLabel\n777\t0\tm.one\n"
        await store.refreshStatus()
        #expect(store.jobs.first?.status == .running(pid: 777))
    }

    @Test func failedStatusReadKeepsLastStatus() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.agent("m.one")
        let broken = LockedText("")
        let runner = FakeLaunchctlRunner { arguments in
            if broken.value == "yes" { throw LaunchctlError.cannotRun("gone") }
            switch arguments.first {
            case "list": return FakeLaunchctlRunner.ok("PID\tStatus\tLabel\n55\t0\tm.one\n")
            case "print-disabled": return FakeLaunchctlRunner.ok("disabled services = {\n}\n")
            default: return FakeLaunchctlRunner.fail(113, "Could not find service")
            }
        }
        let store = makeStore(box, runner: runner)
        await store.reload()
        #expect(store.jobs.first?.status == .running(pid: 55))
        broken.value = "yes"
        await store.refreshStatus()
        #expect(store.jobs.first?.status == .running(pid: 55))
    }

    @Test func toastDisappearsByItself() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let store = makeStore(box)
        store.showToast("저장 완료")
        #expect(store.toast?.text == "저장 완료")
        try await Task.sleep(for: JobStore.toastDuration + .milliseconds(300))
        #expect(store.toast == nil)
    }
}

/// 테스트 중 바꾸는 글자 하나(가짜 실행기가 다른 스레드에서 읽는다).
private final class LockedText: @unchecked Sendable {
    private let lock = NSLock()
    private var text: String
    init(_ text: String) { self.text = text }
    var value: String {
        get { lock.lock(); defer { lock.unlock() }; return text }
        set { lock.lock(); text = newValue; lock.unlock() }
    }
}
