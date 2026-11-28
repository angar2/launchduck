// 작업 저장소의 탭 이동(내 작업 ↔ 그 외, 선택 이동, 읽기 전용 막기)의 단위 테스트. 임시 폴더와 가짜 launchctl만 쓴다
import Foundation
import Testing
@testable import Launchduck

private struct MoveBox {
    let root: URL
    var paths: AppPaths {
        AppPaths(appDataDirectory: root.appendingPathComponent("data", isDirectory: true),
                 launchAgentsDirectory: root.appendingPathComponent("agents", isDirectory: true))
    }

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-move-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("agents"), withIntermediateDirectories: true)
    }

    func agent(_ label: String) throws {
        let dict: [String: Any] = ["Label": label, "StartInterval": 3600]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: paths.launchAgentsDirectory.appendingPathComponent("\(label).plist"))
    }

    /// 실행 파일 경로(`ProgramArguments` 첫 칸)를 가진 설정 파일.
    func agent(_ label: String, program: String) throws {
        let dict: [String: Any] = ["Label": label, "ProgramArguments": [program], "StartInterval": 3600]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: paths.launchAgentsDirectory.appendingPathComponent("\(label).plist"))
    }

    func jobsJSON(_ text: String) throws {
        try FileManager.default.createDirectory(at: paths.appDataDirectory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: paths.jobsFile)
    }

    func jobsText() throws -> String { try String(contentsOf: paths.jobsFile, encoding: .utf8) }

    func appData() throws -> AppData { try AppData.decode(Data(contentsOf: paths.jobsFile)) }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

@MainActor
struct JobStoreMoveTests {
    private func makeStore(_ box: MoveBox) -> JobStore {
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

    /// 내 작업 a·b·c(미분류, Label 순)와 그 외 x·y.
    private func makeLoadedStore(_ box: MoveBox) async throws -> JobStore {
        for label in ["a.job", "b.job", "c.job", "x.job", "y.job"] { try box.agent(label) }
        try box.jobsJSON("""
        {"version": 1, "jobs": {
          "a.job": {"tab": "mine"},
          "b.job": {"description": "둘째", "project": "Sample", "tab": "mine", "extra": 7},
          "c.job": {"tab": "mine"},
          "x.job": {"description": "그 외 설명", "project": "Sample", "tab": "others"}
        }, "top": "keep"}
        """)
        let store = makeStore(box)
        await store.reload()
        return store
    }

    @Test func menuTitleFollowsTheTab() {
        #expect(JobStore.moveTitle(for: .mine) == "내 작업에서 빼기")
        #expect(JobStore.moveTitle(for: .others) == "내 작업으로 옮기기")
    }

    @Test func movingMineJobToOthersWritesOnlyTheTabAndShowsMovedToast() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        let store = try await makeLoadedStore(box)

        let moved = await store.moveToOtherTab("b.job")

        #expect(moved)
        #expect(store.jobs(in: .mine).map(\.label) == ["a.job", "c.job"])
        #expect(store.jobs(in: .others).map(\.label) == ["b.job", "x.job", "y.job"])
        #expect(store.count(in: .mine) == 2)
        #expect(store.toast?.text == "이동 완료")
        let data = try box.appData()
        #expect(data.jobs["b.job"] == AppDataEntry(description: "둘째", project: "Sample", tab: .others))
        #expect(data.jobs["a.job"]?.tab == .mine)
        // 알 수 없는 칸은 그대로 남는다.
        let text = try box.jobsText()
        #expect(text.contains(#""extra" : 7"#))
        #expect(text.contains(#""top" : "keep""#))
    }

    @Test func movingOthersJobToMineLandsInItsOwnProjectFolder() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        let store = try await makeLoadedStore(box)

        let moved = await store.moveToOtherTab("x.job")

        #expect(moved)
        #expect(store.toast?.text == "이동 완료")
        #expect(store.folders.map(\.title) == ["Sample", "미분류"])
        #expect(store.folders.first?.jobs.map(\.label) == ["b.job", "x.job"])
        #expect(try box.appData().jobs["x.job"] == AppDataEntry(description: "그 외 설명", project: "Sample", tab: .mine))
    }

    @Test func jobWithoutAppDataEntryGetsOneWhenMovedToMine() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        let store = try await makeLoadedStore(box)

        await store.moveToOtherTab("y.job")

        #expect(store.jobs(in: .mine).map(\.label).contains("y.job"))
        #expect(try box.appData().jobs["y.job"]?.tab == .mine)
    }

    // MARK: 내 작업으로 옮길 때 프로젝트 채우기

    @Test func movingToMineFillsAnEmptyProjectWithTheOriginAppNameButNotTheDescription() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        try box.agent("up.job", program: "/Applications/VendorA.app/Contents/MacOS/updater")
        let store = makeStore(box)
        await store.reload()

        let moved = await store.moveToOtherTab("up.job")

        #expect(moved)
        #expect(try box.appData().jobs["up.job"] == AppDataEntry(description: nil, project: "VendorA", tab: .mine))
        #expect(store.folders.map(\.title) == ["VendorA"])
        #expect(store.jobs.first?.description == nil)
    }

    @Test func movingToMineKeepsAnExistingProjectAndDescription() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        try box.agent("up.job", program: "/Applications/VendorA.app/Contents/MacOS/updater")
        try box.jobsJSON(#"{"version": 1, "jobs": {"up.job": {"description": "내가 적음", "project": "Sample", "tab": "others"}}}"#)
        let store = makeStore(box)
        await store.reload()

        await store.moveToOtherTab("up.job")

        #expect(try box.appData().jobs["up.job"] == AppDataEntry(description: "내가 적음", project: "Sample", tab: .mine))
    }

    @Test func movingToMineFillsOnlyAnEmptyProjectAndKeepsTheDescription() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        try box.agent("up.job", program: "/Applications/VendorA.app/Contents/MacOS/updater")
        try box.jobsJSON(#"{"version": 1, "jobs": {"up.job": {"description": "설명만 있음", "tab": "others"}}}"#)
        let store = makeStore(box)
        await store.reload()

        await store.moveToOtherTab("up.job")

        #expect(try box.appData().jobs["up.job"] == AppDataEntry(description: "설명만 있음", project: "VendorA", tab: .mine))
    }

    @Test func movingToMineCutsALongOriginAppNameAtTwentyCharacters() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        try box.agent("up.job", program: "/Applications/AVeryLongApplicationNameIndeed.app/Contents/MacOS/x")
        let store = makeStore(box)
        await store.reload()

        await store.moveToOtherTab("up.job")

        #expect(try box.appData().jobs["up.job"]?.project == "AVeryLongApplication")
    }

    @Test func movingToMineLeavesTheProjectEmptyWithoutAnOriginApp() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        try box.agent("plain.job", program: "/usr/local/bin/tool")
        try box.agent("none.job")
        let store = makeStore(box)
        await store.reload()

        await store.moveToOtherTab("plain.job")
        await store.moveToOtherTab("none.job")

        #expect(try box.appData().jobs["plain.job"] == AppDataEntry(description: nil, project: nil, tab: .mine))
        #expect(try box.appData().jobs["none.job"] == AppDataEntry(description: nil, project: nil, tab: .mine))
    }

    @Test func movingToOthersDoesNotTouchTheProject() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        try box.agent("up.job", program: "/Applications/VendorA.app/Contents/MacOS/updater")
        try box.jobsJSON(#"{"version": 1, "jobs": {"up.job": {"tab": "mine"}}}"#)
        let store = makeStore(box)
        await store.reload()

        await store.moveToOtherTab("up.job")

        #expect(try box.appData().jobs["up.job"] == AppDataEntry(description: nil, project: nil, tab: .others))
    }

    @Test func movingToMineExpandsACollapsedFolderOfTheFilledProject() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        try box.agent("one.job", program: "/Applications/VendorA.app/Contents/MacOS/a")
        try box.agent("two.job", program: "/Applications/VendorA.app/Contents/MacOS/b")
        try box.jobsJSON(#"{"version": 1, "jobs": {"one.job": {"tab": "others"}, "two.job": {"project": "VendorA", "tab": "mine"}}}"#)
        let store = makeStore(box)
        await store.reload()
        let folder = try #require(store.folders.first)
        store.toggleFolder(folder)
        #expect(store.isCollapsed(folder))

        await store.moveToOtherTab("one.job")

        #expect(!store.isCollapsed(try #require(store.folders.first)))
    }

    @Test func movingTheSelectedJobSelectsTheNextOneInVisualOrder() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        let store = try await makeLoadedStore(box)
        // 화면 순서: Sample 폴더(b.job), 미분류(a.job, c.job)
        #expect(store.visualOrder.map(\.label) == ["b.job", "a.job", "c.job"])
        #expect(store.selectedLabel == "b.job")

        await store.moveToOtherTab("b.job")

        #expect(store.selectedLabel == "a.job")
    }

    @Test func movingTheLastSelectedJobSelectsThePreviousOne() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        let store = try await makeLoadedStore(box)
        store.select("c.job")

        await store.moveToOtherTab("c.job")

        #expect(store.selectedLabel == "a.job")
    }

    @Test func movingAnotherJobKeepsTheSelection() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        let store = try await makeLoadedStore(box)
        store.select("a.job")

        await store.moveToOtherTab("c.job")

        #expect(store.selectedLabel == "a.job")
        #expect(store.selectedJob?.label == "a.job")
    }

    @Test func movingTheSelectedOthersJobSelectsTheNextOtherJob() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        let store = try await makeLoadedStore(box)
        store.selectTab(.others)
        #expect(store.selectedLabel == "x.job")

        await store.moveToOtherTab("x.job")

        #expect(store.tab == .others)
        #expect(store.selectedLabel == "y.job")
    }

    @Test func movingTheOnlyJobLeavesNothingSelected() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        try box.agent("only.job")
        try box.jobsJSON(#"{"version": 1, "jobs": {"only.job": {"tab": "mine"}}}"#)
        let store = makeStore(box)
        await store.reload()
        #expect(store.selectedLabel == "only.job")

        await store.moveToOtherTab("only.job")

        #expect(store.selectedLabel == nil)
        #expect(store.selectedJob == nil)
    }

    @Test func movingBackAndForthRestoresTheOriginalTab() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        let store = try await makeLoadedStore(box)

        await store.moveToOtherTab("a.job")
        await store.moveToOtherTab("a.job")

        #expect(store.jobs(in: .mine).map(\.label) == ["a.job", "b.job", "c.job"])
        #expect(try box.appData().jobs["a.job"]?.tab == .mine)
    }

    @Test func brokenJobsJSONBlocksTheMoveAndShowsReadOnlyToast() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        try box.agent("a.job")
        let broken = "{ broken"
        try box.jobsJSON(broken)
        let store = makeStore(box)
        await store.reload()
        #expect(store.isAppDataReadOnly)

        let moved = await store.moveToOtherTab("a.job")

        #expect(!moved)
        #expect(store.toast?.text == JobStore.corruptAppDataMessage)
        #expect(store.jobs.first?.tab == .others)
        #expect(try box.jobsText() == broken)
    }

    @Test func unknownLabelDoesNothing() async throws {
        let box = try MoveBox()
        defer { box.cleanUp() }
        let store = try await makeLoadedStore(box)
        let before = try box.jobsText()

        let moved = await store.moveToOtherTab("nope.job")

        #expect(!moved)
        #expect(store.toast == nil)
        #expect(try box.jobsText() == before)
    }
}
