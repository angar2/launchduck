// 일정 저장이 파일 고쳐 쓰기·켜진 작업만 다시 올리기·알림·내 작업만 허용·실행 중 막기를 지키는지 시험한다. 임시 폴더와 가짜 launchd만 쓴다
import Foundation
import Testing
@testable import Launchduck

/// 다시 올리기 호출만 기록하는 가짜 조작기. 올라간 작업·PID는 가짜 실행기가 답한다.
private final class ScheduleFakeLaunchd: JobControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    var reloadFailure: LaunchctlError?
    let loaded: Set<String>
    let running: [String: Int]
    let disabled: Set<String>

    init(loaded: Set<String>, running: [String: Int] = [:], disabled: Set<String> = []) {
        self.loaded = loaded
        self.running = running
        self.disabled = disabled
    }

    var calls: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    private func record(_ call: String) {
        lock.lock()
        recorded.append(call)
        lock.unlock()
    }

    func turnOn(label: String, fileURL: URL) async throws { record("turnOn \(label)") }
    func turnOff(label: String) async throws { record("turnOff \(label)") }
    func runNow(label: String) async throws { record("runNow \(label)") }
    func restart(label: String) async throws { record("restart \(label)") }
    func reload(label: String, fileURL: URL) async throws {
        record("reload \(label) \(fileURL.lastPathComponent)")
        if let reloadFailure { throw reloadFailure }
    }

    var runner: FakeLaunchctlRunner {
        FakeLaunchctlRunner { [self] arguments in
            switch arguments.first {
            case "list":
                let rows = loaded.sorted().map { "\(running[$0].map(String.init) ?? "-")\t0\t\($0)" }
                return FakeLaunchctlRunner.ok((["PID\tStatus\tLabel"] + rows).joined(separator: "\n") + "\n")
            case "print-disabled":
                let rows = disabled.sorted().map { "\t\"\($0)\" => disabled" }
                return FakeLaunchctlRunner.ok((["disabled services = {"] + rows + ["}"]).joined(separator: "\n") + "\n")
            case "print":
                let label = arguments[1].split(separator: "/").last.map(String.init) ?? ""
                guard loaded.contains(label) else { return FakeLaunchctlRunner.fail(113, "Could not find service") }
                let pidLine = running[label].map { "\tpid = \($0)\n" } ?? ""
                return FakeLaunchctlRunner.ok("gui/501/\(label) = {\n\tstate = \(running[label] == nil ? "not running" : "running")\n\truns = 1\n\(pidLine)\tlast exit code = 0\n}\n")
            default:
                return FakeLaunchctlRunner.fail(1, "unexpected")
            }
        }
    }
}

private struct ScheduleSandbox {
    let root: URL
    var paths: AppPaths {
        AppPaths(appDataDirectory: root.appendingPathComponent("data", isDirectory: true),
                 launchAgentsDirectory: root.appendingPathComponent("agents", isDirectory: true))
    }

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-schedule-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("agents"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("data"), withIntermediateDirectories: true)
    }

    @discardableResult
    func agent(_ label: String, _ plist: [String: Any] = [:]) throws -> URL {
        var dict = plist
        dict["Label"] = label
        dict["ProgramArguments"] = ["/bin/sh", "-c", "echo hi"]
        let url = paths.launchAgentsDirectory.appendingPathComponent("\(label).plist")
        try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0).write(to: url)
        return url
    }

    func jobsJSON(_ text: String) throws { try Data(text.utf8).write(to: paths.jobsFile) }

    func plist(_ label: String) throws -> [String: Any] {
        let data = try Data(contentsOf: paths.launchAgentsDirectory.appendingPathComponent("\(label).plist"))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    func backupExists(_ label: String) -> Bool {
        FileManager.default.fileExists(atPath: paths.backupsDirectory.appendingPathComponent("\(label).plist").path)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

@MainActor
struct JobStoreScheduleTests {
    private let daily: [String: Any] = ["StartCalendarInterval": ["Hour": 3, "Minute": 17]]

    private func makeStore(_ box: ScheduleSandbox, launchd: ScheduleFakeLaunchd) async -> JobStore {
        let reader = LaunchctlStatusReader(runner: launchd.runner, target: LaunchdTarget(uid: 501))
        let store = JobStore(paths: box.paths, source: JobSource(paths: box.paths, reader: reader),
                             controller: launchd, refreshInterval: .seconds(60))
        await store.reload()
        return store
    }

    private func weekdaysDraft(for store: JobStore, label: String, weekdays: Set<Int>, hour: String = "04", minute: String = "30") -> ScheduleDraft {
        var draft = ScheduleDraft(schedule: store.jobs.first { $0.label == label }!.schedule)
        draft.kind = .fixedTime
        draft.hourText = hour
        draft.minuteText = minute
        draft.weekdays = weekdays
        return draft
    }

    private func job(_ store: JobStore, _ label: String) -> Job { store.jobs.first { $0.label == label }! }

    // MARK: 저장

    @Test func savingOnARunningScheduleJobRewritesTheFileReloadsAndUpdatesTheText() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        try box.agent("test.daily", daily)
        try box.jobsJSON(#"{"jobs": {"test.daily": {"tab": "mine"}}}"#)
        let launchd = ScheduleFakeLaunchd(loaded: ["test.daily"])
        let store = await makeStore(box, launchd: launchd)
        #expect(job(store, "test.daily").schedule.text == "매일 오전 3:17")

        let saved = await store.saveSchedule(weekdaysDraft(for: store, label: "test.daily", weekdays: [1, 3, 5]), label: "test.daily")

        #expect(saved)
        #expect(launchd.calls == ["reload test.daily test.daily.plist"])
        #expect(job(store, "test.daily").schedule.text == "월·수·금요일 오전 4:30")
        #expect(store.toast?.text == "저장 완료")
        #expect(box.backupExists("test.daily"))
        #expect(!store.isControlPending("test.daily"))
    }

    @Test func savingAnIntervalDropsTheCalendarKeyAndKeepsOthers() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        try box.agent("test.daily", daily.merging(["StandardOutPath": "/tmp/x.log"]) { $1 })
        try box.jobsJSON(#"{"jobs": {"test.daily": {"tab": "mine"}}}"#)
        let store = await makeStore(box, launchd: ScheduleFakeLaunchd(loaded: ["test.daily"]))
        var draft = ScheduleDraft(schedule: job(store, "test.daily").schedule)
        draft.kind = .interval
        draft.countText = "30"

        #expect(await store.saveSchedule(draft, label: "test.daily"))

        let result = try box.plist("test.daily")
        #expect(result["StartInterval"] as? Int == 1800)
        #expect(result["StartCalendarInterval"] == nil)
        #expect(result["StandardOutPath"] as? String == "/tmp/x.log")
        #expect(job(store, "test.daily").schedule.text == "30분마다")
    }

    @Test func aDisabledJobOnlyGetsTheFileChangedAndIsNotLoaded() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        try box.agent("test.off", daily)
        try box.jobsJSON(#"{"jobs": {"test.off": {"tab": "mine"}}}"#)
        let launchd = ScheduleFakeLaunchd(loaded: [], disabled: ["test.off"])
        let store = await makeStore(box, launchd: launchd)
        #expect(job(store, "test.off").status == .off)

        let saved = await store.saveSchedule(weekdaysDraft(for: store, label: "test.off", weekdays: [0]), label: "test.off")

        #expect(saved)
        #expect(launchd.calls.isEmpty)
        #expect(job(store, "test.off").schedule.text == "일요일 오전 4:30")
        #expect(job(store, "test.off").status == .off)
        #expect(store.toast?.text == "저장 완료")
    }

    @Test func noWeekdayShowsTheToastAndChangesNothing() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        let url = try box.agent("test.daily", daily)
        try box.jobsJSON(#"{"jobs": {"test.daily": {"tab": "mine"}}}"#)
        let launchd = ScheduleFakeLaunchd(loaded: ["test.daily"])
        let store = await makeStore(box, launchd: launchd)
        let before = try Data(contentsOf: url)

        let saved = await store.saveSchedule(weekdaysDraft(for: store, label: "test.daily", weekdays: []), label: "test.daily")

        #expect(!saved)
        #expect(store.toast?.text == "요일 선택 필요")
        #expect(launchd.calls.isEmpty)
        #expect(try Data(contentsOf: url) == before)
        #expect(!box.backupExists("test.daily"))
    }

    @Test func reloadFailureAfterWritingShowsTheLaunchctlSentenceAndClosesTheWindow() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        try box.agent("test.daily", daily)
        try box.jobsJSON(#"{"jobs": {"test.daily": {"tab": "mine"}}}"#)
        let launchd = ScheduleFakeLaunchd(loaded: ["test.daily"])
        launchd.reloadFailure = .commandFailed(arguments: ["bootstrap"], exitCode: 5, message: "Bootstrap failed: 5: Input/output error")
        let store = await makeStore(box, launchd: launchd)

        let saved = await store.saveSchedule(weekdaysDraft(for: store, label: "test.daily", weekdays: [2]), label: "test.daily")

        #expect(saved)
        #expect(store.toast?.text == "Bootstrap failed: 5: Input/output error")
        #expect(job(store, "test.daily").schedule.text == "화요일 오전 4:30")
        #expect(!store.isControlPending("test.daily"))
    }

    @Test func symbolicLinkJobHasNoEditAndWritesNothing() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        let outside = box.root.appendingPathComponent("outside.plist")
        try PropertyListSerialization.data(fromPropertyList: ["Label": "test.link", "StartInterval": 600], format: .xml, options: 0).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: box.paths.launchAgentsDirectory.appendingPathComponent("test.link.plist"), withDestinationURL: outside)
        try box.jobsJSON(#"{"jobs": {"test.link": {"tab": "mine"}}}"#)
        let launchd = ScheduleFakeLaunchd(loaded: ["test.link"])
        let store = await makeStore(box, launchd: launchd)
        let before = try Data(contentsOf: outside)

        #expect(!store.canEditSchedule(job(store, "test.link")))
        var draft = ScheduleDraft(schedule: job(store, "test.link").schedule)
        draft.countText = "5"
        #expect(await store.saveSchedule(draft, label: "test.link") == false)
        #expect(try Data(contentsOf: outside) == before)
        #expect(launchd.calls.isEmpty)
    }

    // MARK: 허용 범위

    @Test func onlyMineEditableSchedulesGetAnEditButton() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        try box.agent("test.fixed", daily)
        try box.agent("test.interval", ["StartInterval": 3600])
        try box.agent("test.odd", ["StartInterval": 45])
        try box.agent("test.hourly", ["StartCalendarInterval": ["Minute": 0]])
        try box.agent("test.monthly", ["StartCalendarInterval": ["Day": 1, "Hour": 9, "Minute": 0]])
        try box.agent("test.alive", ["KeepAlive": true])
        try box.agent("test.watch", ["WatchPaths": ["/tmp"]])
        try box.agent("test.login", ["RunAtLoad": true])
        try box.agent("test.none")
        try box.agent("test.other", ["StartInterval": 3600])
        try box.jobsJSON(#"""
        {"jobs": {"test.fixed": {"tab": "mine"}, "test.interval": {"tab": "mine"}, "test.odd": {"tab": "mine"},
                  "test.hourly": {"tab": "mine"}, "test.monthly": {"tab": "mine"}, "test.alive": {"tab": "mine"},
                  "test.watch": {"tab": "mine"}, "test.login": {"tab": "mine"}, "test.none": {"tab": "mine"},
                  "test.other": {"tab": "others"}}}
        """#)
        let store = await makeStore(box, launchd: ScheduleFakeLaunchd(loaded: []))

        let editable = store.jobs.filter { store.canEditSchedule($0) }.map(\.label).sorted()
        #expect(editable == ["test.fixed", "test.interval"])
    }

    @Test func othersTabJobCannotBeSavedEvenWithAnEditableSchedule() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        let url = try box.agent("test.other", ["StartInterval": 3600])
        try box.jobsJSON(#"{"jobs": {"test.other": {"tab": "others"}}}"#)
        let launchd = ScheduleFakeLaunchd(loaded: ["test.other"])
        let store = await makeStore(box, launchd: launchd)
        let before = try Data(contentsOf: url)
        var draft = ScheduleDraft(schedule: job(store, "test.other").schedule)
        draft.countText = "5"

        #expect(await store.saveSchedule(draft, label: "test.other") == false)
        #expect(try Data(contentsOf: url) == before)
        #expect(launchd.calls.isEmpty)
    }

    @Test func runningJobBlocksTheEditAndSaveDoesNothing() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        let url = try box.agent("test.daily", daily)
        try box.jobsJSON(#"{"jobs": {"test.daily": {"tab": "mine"}}}"#)
        let launchd = ScheduleFakeLaunchd(loaded: ["test.daily"], running: ["test.daily": 4242])
        let store = await makeStore(box, launchd: launchd)
        let before = try Data(contentsOf: url)
        #expect(store.isScheduleEditBlocked(job(store, "test.daily")))

        let saved = await store.saveSchedule(weekdaysDraft(for: store, label: "test.daily", weekdays: [1]), label: "test.daily")

        #expect(!saved)
        #expect(try Data(contentsOf: url) == before)
        #expect(launchd.calls.isEmpty)
    }

    @Test func idleJobIsNotBlocked() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        try box.agent("test.daily", daily)
        try box.jobsJSON(#"{"jobs": {"test.daily": {"tab": "mine"}}}"#)
        let store = await makeStore(box, launchd: ScheduleFakeLaunchd(loaded: ["test.daily"]))
        #expect(!store.isScheduleEditBlocked(job(store, "test.daily")))
    }

    @Test func pendingControlBlocksTheEdit() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        try box.agent("test.daily", daily)
        try box.jobsJSON(#"{"jobs": {"test.daily": {"tab": "mine"}}}"#)
        let store = await makeStore(box, launchd: ScheduleFakeLaunchd(loaded: ["test.daily"]))
        store.controlPendingLabels.insert("test.daily")
        #expect(store.isScheduleEditBlocked(job(store, "test.daily")))
    }

    @Test func unknownLabelDoesNothing() async throws {
        let box = try ScheduleSandbox()
        defer { box.cleanUp() }
        let store = await makeStore(box, launchd: ScheduleFakeLaunchd(loaded: []))
        let draft = ScheduleDraft(schedule: .manualOnly)
        #expect(await store.saveSchedule(draft, label: "nope") == false)
        #expect(store.toast == nil)
    }
}
