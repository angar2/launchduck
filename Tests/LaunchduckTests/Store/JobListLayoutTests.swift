// 탭 나누기·폴더 순서·화면 순서·선택 대체 규칙과 카드 글자의 단위 테스트
import Foundation
import Testing
@testable import Launchduck

/// 테스트용 작업 하나를 만든다. 설정 파일은 실제로 쓰지 않는다.
func makeJob(
    _ label: String,
    tab: JobTab? = nil,
    project: String? = nil,
    description: String? = nil,
    plist: [String: Any] = [:]
) -> Job {
    var dict = plist
    dict["Label"] = label
    let definition = JobDefinition(plist: dict, fileURL: URL(fileURLWithPath: "/tmp/\(label).plist"))
    let entry: AppDataEntry? = (tab == nil && project == nil && description == nil)
        ? nil : AppDataEntry(description: description, project: project, tab: tab)
    return Job(definition: definition, appData: entry, isDisabled: false, runtime: .notLoaded, detail: nil)
}

struct JobListLayoutTests {
    private let jobs = [
        makeJob("zeta.job", tab: .mine, project: "beta"),
        makeJob("Alpha.job", tab: .mine, project: "beta"),
        makeJob("loose.job", tab: .mine),
        makeJob("gamma.job", tab: .mine, project: "Alpha"),
        makeJob("delta.job", tab: .mine, project: "alpha2"),
        makeJob("vendor.b", tab: .others),
        makeJob("Vendor.a"),
        makeJob("aaa.unknown"),
    ]

    @Test func splitsTabsAndUnrecordedGoToOthers() {
        #expect(JobListLayout.jobs(in: .mine, from: jobs).count == 5)
        #expect(JobListLayout.jobs(in: .others, from: jobs).map(\.label) == ["aaa.unknown", "Vendor.a", "vendor.b"])
    }

    @Test func foldersAreNameOrderedWithUnclassifiedLast() {
        let folders = JobListLayout.folders(of: jobs)
        #expect(folders.map(\.title) == ["Alpha", "alpha2", "beta", "미분류"])
        #expect(folders.map { $0.jobs.map(\.label) } == [["gamma.job"], ["delta.job"], ["Alpha.job", "zeta.job"], ["loose.job"]])
        #expect(folders.last?.project == nil)
    }

    @Test func visualOrderFlattensFolders() {
        #expect(JobListLayout.visualOrder(of: .mine, in: jobs).map(\.label)
            == ["gamma.job", "delta.job", "Alpha.job", "zeta.job", "loose.job"])
        #expect(JobListLayout.visualOrder(of: .others, in: jobs).map(\.label) == ["aaa.unknown", "Vendor.a", "vendor.b"])
    }

    @Test func emptyFoldersDisappear() {
        #expect(JobListLayout.folders(of: [makeJob("x", tab: .others)]).isEmpty)
    }

    @Test func replacementPrefersNextThenPrevious() {
        let before = ["a", "b", "c", "d"]
        #expect(JobListLayout.replacement(for: "b", previousOrder: before, currentOrder: ["a", "c", "d"]) == "c")
        #expect(JobListLayout.replacement(for: "d", previousOrder: before, currentOrder: ["a", "b", "c"]) == "c")
        // 바로 다음도 같이 빠졌으면 그다음 남은 작업
        #expect(JobListLayout.replacement(for: "b", previousOrder: before, currentOrder: ["a", "d"]) == "d")
        #expect(JobListLayout.replacement(for: "a", previousOrder: before, currentOrder: []) == nil)
        #expect(JobListLayout.replacement(for: "z", previousOrder: before, currentOrder: ["c"]) == "c")
    }

    @Test func cardScheduleTextOnlyForFixedTimeAndInterval() {
        #expect(makeJob("a", plist: ["StartCalendarInterval": ["Hour": 7, "Minute": 0]]).cardScheduleText == "매일 오전 7:00")
        #expect(makeJob("b", plist: ["StartInterval": 3600]).cardScheduleText == "1시간마다")
        #expect(makeJob("c", plist: ["KeepAlive": true]).cardScheduleText == nil)
        #expect(makeJob("d", plist: ["RunAtLoad": true]).cardScheduleText == nil)
        #expect(makeJob("e").cardScheduleText == nil)
    }

    @Test func cardSubtitleIsDescriptionForMineAndOriginForOthers() {
        let program = ["ProgramArguments": ["/Applications/VendorA.app/Contents/Library/LoginItems/Helper.app/Contents/MacOS/helper", "--wake"]]
        #expect(makeJob("m", tab: .mine, description: "매일 정리", plist: program).cardSubtitle == "매일 정리")
        #expect(makeJob("m2", tab: .mine).cardSubtitle == nil)
        #expect(makeJob("o", tab: .others, description: "숨은 설명", plist: program).cardSubtitle == "VendorA.app")
        #expect(makeJob("o2", plist: ["Program": "/usr/local/bin/tool"]).cardSubtitle == nil)
    }

    @Test func originAppName() {
        #expect(Job.originAppName(programPath: "/Applications/VendorB.app/Contents/MacOS/sync") == "VendorB.app")
        #expect(Job.originAppName(programPath: "/Users/tester/.app/run") == nil)
        #expect(Job.originAppName(programPath: "/bin/sh") == nil)
        #expect(Job.originAppName(programPath: nil) == nil)
    }
}
