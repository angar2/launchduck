// 작업 조작(켜기·끄기·지금 실행·다시 시작)이 알림·상태 다시 읽기·내 작업만 허용 규칙을 지키는지 시험한다. 가짜 launchd만 쓴다
import Foundation
import Testing
@testable import Launchduck

/// 올라가 있는 작업·꺼짐 목록·돌고 있는 PID를 들고 있다가 `launchctl` 읽기 명령에 답하고, 조작 명령으로 바뀌는 가짜 launchd.
private final class FakeLaunchd: JobControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var loaded: Set<String>
    private var disabled: Set<String> = []
    private var pids: [String: Int] = [:]
    private var recorded: [String] = []
    var failure: LaunchctlError?

    init(loaded: Set<String>) { self.loaded = loaded }

    var calls: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func setPID(_ pid: Int?, for label: String) {
        lock.lock()
        pids[label] = pid
        lock.unlock()
    }

    private func record(_ call: String) throws {
        lock.lock()
        recorded.append(call)
        lock.unlock()
        if let failure { throw failure }
    }

    private func mutate(_ change: () -> Void) {
        lock.lock()
        change()
        lock.unlock()
    }

    func turnOn(label: String, fileURL: URL) async throws {
        try record("turnOn \(label) \(fileURL.lastPathComponent)")
        mutate { disabled.remove(label); loaded.insert(label) }
    }

    func turnOff(label: String) async throws {
        try record("turnOff \(label)")
        mutate { disabled.insert(label); loaded.remove(label); pids[label] = nil }
    }

    func runNow(label: String) async throws {
        try record("runNow \(label)")
        setPID(4242, for: label)
    }

    func restart(label: String) async throws {
        try record("restart \(label)")
        setPID(5151, for: label)
    }

    func reload(label: String, fileURL: URL) async throws {
        try record("reload \(label) \(fileURL.lastPathComponent)")
    }

    /// 읽기 명령에 답하는 실행기.
    var runner: FakeLaunchctlRunner {
        FakeLaunchctlRunner { [self] arguments in
            lock.lock()
            defer { lock.unlock() }
            switch arguments.first {
            case "list":
                let rows = loaded.sorted().map { "\(pids[$0].map(String.init) ?? "-")\t0\t\($0)" }
                return FakeLaunchctlRunner.ok((["PID\tStatus\tLabel"] + rows).joined(separator: "\n") + "\n")
            case "print-disabled":
                let rows = disabled.sorted().map { "\t\"\($0)\" => disabled" }
                return FakeLaunchctlRunner.ok((["disabled services = {"] + rows + ["}"]).joined(separator: "\n") + "\n")
            case "print":
                let label = arguments[1].split(separator: "/").last.map(String.init) ?? ""
                guard loaded.contains(label) else { return FakeLaunchctlRunner.fail(113, "Could not find service") }
                let pidLine = pids[label].map { "\tpid = \($0)\n" } ?? ""
                return FakeLaunchctlRunner.ok("gui/501/\(label) = {\n\tstate = \(pids[label] == nil ? "not running" : "running")\n\truns = 1\n\(pidLine)\tlast exit code = 0\n}\n")
            default:
                return FakeLaunchctlRunner.fail(1, "unexpected")
            }
        }
    }
}

private struct ControlSandbox {
    let root: URL
    var paths: AppPaths {
        AppPaths(appDataDirectory: root.appendingPathComponent("data", isDirectory: true),
                 launchAgentsDirectory: root.appendingPathComponent("agents", isDirectory: true))
    }

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-control-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("agents"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("data"), withIntermediateDirectories: true)
    }

    func agent(_ label: String, _ plist: [String: Any] = [:]) throws {
        var dict = plist
        dict["Label"] = label
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: paths.launchAgentsDirectory.appendingPathComponent("\(label).plist"))
    }

    func jobsJSON(_ text: String) throws { try Data(text.utf8).write(to: paths.jobsFile) }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

@MainActor
struct JobStoreControlTests {
    /// 내 작업 두 개(`test.daily` 올라가 있음, `test.alive` 올라가 있음)와 그 외 작업 하나(`test.other`)를 가진 저장소.
    private func makeStore(_ box: ControlSandbox, launchd: FakeLaunchd) async throws -> JobStore {
        try box.agent("test.daily", ["StartCalendarInterval": ["Hour": 3, "Minute": 17]])
        try box.agent("test.alive", ["KeepAlive": true])
        try box.agent("test.other", ["StartInterval": 3600])
        try box.jobsJSON(#"{"jobs": {"test.daily": {"tab": "mine"}, "test.alive": {"tab": "mine"}, "test.other": {"tab": "others"}}}"#)
        let reader = LaunchctlStatusReader(runner: launchd.runner, target: LaunchdTarget(uid: 501))
        let store = JobStore(paths: box.paths, source: JobSource(paths: box.paths, reader: reader),
                             controller: launchd, refreshInterval: .seconds(60))
        await store.reload()
        return store
    }

    private func status(_ store: JobStore, _ label: String) -> JobStatus? {
        store.jobs.first { $0.label == label }?.status
    }

    @Test func turningOffShowsOffAndToast() async throws {
        let box = try ControlSandbox()
        defer { box.cleanUp() }
        let launchd = FakeLaunchd(loaded: ["test.daily", "test.alive", "test.other"])
        let store = try await makeStore(box, launchd: launchd)
        #expect(status(store, "test.daily") == .waiting)

        await store.setEnabled(false, label: "test.daily")

        #expect(launchd.calls == ["turnOff test.daily"])
        #expect(status(store, "test.daily") == .off)
        #expect(store.toast?.text == "끄기 완료")
        #expect(!store.isControlPending("test.daily"))
    }

    @Test func turningOnPassesTheSettingsFileAndShowsToast() async throws {
        let box = try ControlSandbox()
        defer { box.cleanUp() }
        let launchd = FakeLaunchd(loaded: ["test.alive", "test.other"])
        let store = try await makeStore(box, launchd: launchd)
        #expect(status(store, "test.daily") == .off)

        await store.setEnabled(true, label: "test.daily")

        #expect(launchd.calls == ["turnOn test.daily test.daily.plist"])
        #expect(status(store, "test.daily") == .waiting)
        #expect(store.toast?.text == "켜기 완료")
    }

    @Test func runNowShowsRunningPidAndToast() async throws {
        let box = try ControlSandbox()
        defer { box.cleanUp() }
        let launchd = FakeLaunchd(loaded: ["test.daily", "test.alive", "test.other"])
        let store = try await makeStore(box, launchd: launchd)
        store.select("test.daily")

        await store.runNow(label: "test.daily")

        #expect(launchd.calls == ["runNow test.daily"])
        #expect(status(store, "test.daily") == .running(pid: 4242))
        #expect(store.toast?.text == "실행 시작")
    }

    @Test func restartChangesPidAndShowsToast() async throws {
        let box = try ControlSandbox()
        defer { box.cleanUp() }
        let launchd = FakeLaunchd(loaded: ["test.daily", "test.alive", "test.other"])
        launchd.setPID(900, for: "test.alive")
        let store = try await makeStore(box, launchd: launchd)
        #expect(status(store, "test.alive") == .running(pid: 900))

        await store.restart(label: "test.alive")

        #expect(status(store, "test.alive") == .running(pid: 5151))
        #expect(store.toast?.text == "다시 시작 완료")
    }

    @Test func failureShowsTheLaunchctlSentenceAndRestoresActualState() async throws {
        let box = try ControlSandbox()
        defer { box.cleanUp() }
        let launchd = FakeLaunchd(loaded: ["test.alive", "test.other"])
        let store = try await makeStore(box, launchd: launchd)
        launchd.failure = .commandFailed(arguments: ["bootstrap"], exitCode: 5,
                                         message: "Bootstrap failed: 5: Input/output error")

        await store.setEnabled(true, label: "test.daily")

        #expect(store.toast?.text == "Bootstrap failed: 5: Input/output error")
        // 켜지지 않았으니 실제 값 그대로 꺼짐이다.
        #expect(status(store, "test.daily") == .off)
        #expect(!store.isControlPending("test.daily"))
    }

    @Test func othersTabJobsAreNeverControlled() async throws {
        let box = try ControlSandbox()
        defer { box.cleanUp() }
        let launchd = FakeLaunchd(loaded: ["test.daily", "test.alive", "test.other"])
        let store = try await makeStore(box, launchd: launchd)
        let other = try #require(store.jobs.first { $0.label == "test.other" })
        #expect(!store.canControl(other))

        await store.setEnabled(false, label: "test.other")
        await store.runNow(label: "test.other")
        await store.restart(label: "test.other")

        #expect(launchd.calls.isEmpty)
        #expect(store.toast == nil)
    }

    @Test func alreadyInThatStateDoesNothing() async throws {
        let box = try ControlSandbox()
        defer { box.cleanUp() }
        let launchd = FakeLaunchd(loaded: ["test.alive", "test.other"])
        let store = try await makeStore(box, launchd: launchd)

        await store.setEnabled(false, label: "test.daily")   // 이미 꺼져 있음
        await store.setEnabled(true, label: "test.alive")    // 이미 켜져 있음

        #expect(launchd.calls.isEmpty)
        #expect(store.toast == nil)
    }

    @Test func unknownLabelIsIgnored() async throws {
        let box = try ControlSandbox()
        defer { box.cleanUp() }
        let launchd = FakeLaunchd(loaded: ["test.daily"])
        let store = try await makeStore(box, launchd: launchd)
        await store.runNow(label: "test.missing")
        #expect(launchd.calls.isEmpty)
    }
}
