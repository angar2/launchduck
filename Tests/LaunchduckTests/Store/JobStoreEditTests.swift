// 작업 저장소의 설명·프로젝트·탭 편집(쓰기 뒤 화면 반영·알림·읽기 전용 막기)의 단위 테스트. 임시 폴더와 가짜 launchctl만 쓴다
import Foundation
import Testing
@testable import Launchduck

private struct EditBox {
    let root: URL
    var paths: AppPaths {
        AppPaths(appDataDirectory: root.appendingPathComponent("data", isDirectory: true),
                 launchAgentsDirectory: root.appendingPathComponent("agents", isDirectory: true))
    }

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-edit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("agents"), withIntermediateDirectories: true)
    }

    func agent(_ label: String) throws {
        let dict: [String: Any] = ["Label": label, "StartInterval": 3600]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: paths.launchAgentsDirectory.appendingPathComponent("\(label).plist"))
    }

    func jobsJSON(_ text: String) throws {
        try FileManager.default.createDirectory(at: paths.appDataDirectory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: paths.jobsFile)
    }

    func jobsText() throws -> String { try String(contentsOf: paths.jobsFile, encoding: .utf8) }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

@MainActor
struct JobStoreEditTests {
    private func makeStore(_ box: EditBox) -> JobStore {
        let runner = FakeLaunchctlRunner { arguments in
            switch arguments.first {
            case "list": FakeLaunchctlRunner.ok("PID\tStatus\tLabel\n")
            case "print-disabled": FakeLaunchctlRunner.ok("disabled services = {\n}\n")
            default: FakeLaunchctlRunner.fail(113, "Could not find service")
            }
        }
        let reader = LaunchctlStatusReader(runner: runner, target: LaunchdTarget(uid: 501))
        return JobStore(paths: box.paths, source: JobSource(paths: box.paths, reader: reader), refreshInterval: .seconds(60))
    }

    @Test func savingDescriptionShowsNewTextAndSavedToast() async throws {
        let box = try EditBox()
        defer { box.cleanUp() }
        try box.agent("a.job")
        try box.jobsJSON(#"{"version": 1, "jobs": {"a.job": {"description": "옛 설명", "tab": "mine"}}}"#)
        let store = makeStore(box)
        await store.reload()

        let saved = await store.setDescription("  새 설명\n둘째 줄 ", for: "a.job")

        #expect(saved)
        #expect(store.jobs.first?.cardSubtitle == "새 설명\n둘째 줄")
        #expect(store.selectedJob?.description == "새 설명\n둘째 줄")
        #expect(store.toast?.text == "저장 완료")
        #expect(try box.jobsText().contains("새 설명"))
    }

    @Test func otherJobsAndFieldsSurviveASave() async throws {
        let box = try EditBox()
        defer { box.cleanUp() }
        try box.agent("a.job")
        try box.agent("b.job")
        try box.jobsJSON("""
        {"version": 1, "jobs": {
          "a.job": {"description": "가", "project": "Sample", "tab": "mine"},
          "b.job": {"description": "나", "project": "alpha", "tab": "mine"},
          "gone.job": {"description": "사라짐", "tab": "mine"}
        }}
        """)
        let store = makeStore(box)
        await store.reload()
        await store.setDescription("바뀜", for: "a.job")

        let data = try AppData.decode(Data(contentsOf: box.paths.jobsFile))
        #expect(data.jobs["a.job"] == AppDataEntry(description: "바뀜", project: "Sample", tab: .mine))
        #expect(data.jobs["b.job"] == AppDataEntry(description: "나", project: "alpha", tab: .mine))
        #expect(data.jobs["gone.job"]?.description == "사라짐")
    }

    @Test func changingProjectExpandsCollapsedFolderAndEmptyGoesToUnclassified() async throws {
        let box = try EditBox()
        defer { box.cleanUp() }
        try box.agent("a.job")
        try box.agent("b.job")
        try box.jobsJSON(#"{"version": 1, "jobs": {"a.job": {"project": "Sample", "tab": "mine"}, "b.job": {"project": "alpha", "tab": "mine"}}}"#)
        let store = makeStore(box)
        await store.reload()
        let alpha = try #require(store.folders.first { $0.project == "alpha" })
        store.toggleFolder(alpha)
        #expect(store.isCollapsed(alpha))

        await store.setProject("alpha", for: "a.job")
        let moved = try #require(store.folders.first { $0.project == "alpha" })
        #expect(moved.jobs.map(\.label) == ["a.job", "b.job"])
        #expect(!store.isCollapsed(moved))
        #expect(store.projectNames == ["alpha"])

        await store.setProject("   ", for: "a.job")
        #expect(store.folders.map(\.title) == ["alpha", "미분류"])
        #expect(store.jobs.first { $0.label == "a.job" }?.project == nil)
    }

    @Test func unchangedValueWritesNothingAndShowsNoToast() async throws {
        let box = try EditBox()
        defer { box.cleanUp() }
        try box.agent("a.job")
        let original = #"{"version": 1, "jobs": {"a.job": {"description": "그대로", "tab": "mine"}}}"#
        try box.jobsJSON(original)
        let store = makeStore(box)
        await store.reload()

        let saved = await store.setDescription(" 그대로 ", for: "a.job")

        #expect(!saved)
        #expect(store.toast == nil)
        #expect(try box.jobsText() == original)
    }

    @Test func readOnlyStoreRefusesToWrite() async throws {
        let box = try EditBox()
        defer { box.cleanUp() }
        try box.agent("a.job")
        let broken = "{ broken"
        try box.jobsJSON(broken)
        let store = makeStore(box)
        await store.reload()
        #expect(store.isAppDataReadOnly)

        let saved = await store.setDescription("쓰면 안 됨", for: "a.job")

        #expect(!saved)
        #expect(store.toast?.text == JobStore.corruptAppDataMessage)
        #expect(try box.jobsText() == broken)
    }

    @Test func fileBrokenAfterLoadTurnsStoreReadOnlyWithoutOverwriting() async throws {
        let box = try EditBox()
        defer { box.cleanUp() }
        try box.agent("a.job")
        try box.jobsJSON(#"{"version": 1, "jobs": {"a.job": {"tab": "mine"}}}"#)
        let store = makeStore(box)
        await store.reload()
        try box.jobsJSON("{ broken")

        let saved = await store.setDescription("쓰면 안 됨", for: "a.job")

        #expect(!saved)
        #expect(store.isAppDataReadOnly)
        #expect(try box.jobsText() == "{ broken")
    }

    @Test func tabFieldIsWrittenWithCustomToastForTheTabMoveTask() async throws {
        let box = try EditBox()
        defer { box.cleanUp() }
        try box.agent("a.job")
        let store = makeStore(box)
        await store.reload()
        #expect(store.count(in: .others) == 1)

        let saved = await store.updateAppData(.tab(.mine), for: "a.job", toast: "이동 완료")

        #expect(saved)
        #expect(store.count(in: .mine) == 1)
        #expect(store.toast?.text == "이동 완료")
    }

    @Test func firstSaveCreatesJobsJSONInMissingFolder() async throws {
        let box = try EditBox()
        defer { box.cleanUp() }
        try box.agent("a.job")
        let store = makeStore(box)
        await store.reload()
        #expect(!FileManager.default.fileExists(atPath: box.paths.jobsFile.path))

        // 기록이 없는 작업은 그 외 탭이라 편집 화면이 없지만, 쓰기 함수 자체는 항목을 만든다.
        await store.updateAppData(.description("처음"), for: "a.job")
        #expect(try AppData.decode(Data(contentsOf: box.paths.jobsFile)).jobs["a.job"]?.description == "처음")
    }
}
