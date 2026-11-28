// 탭 나누기·프로젝트 폴더·화면 순서·선택 대체 규칙을 계산하는 순수 함수
import Foundation

/// 내 작업 탭의 프로젝트 폴더 하나.
struct JobFolder: Identifiable, Equatable, Sendable {
    /// 프로젝트 이름. nil이면 미분류.
    var project: String?
    var jobs: [Job]

    var id: String { project.map { "project:" + $0 } ?? "unclassified" }
    var title: String { project ?? JobListLayout.unclassifiedTitle }
}

enum JobListLayout {
    static let unclassifiedTitle = "미분류"

    /// 탭에 든 작업. Label 이름순(대소문자 무시).
    static func jobs(in tab: JobTab, from jobs: [Job]) -> [Job] {
        jobs.filter { $0.tab == tab }.sorted { precedes($0.label, $1.label) }
    }

    /// 내 작업 탭의 폴더: 이름순(대소문자 무시), 미분류는 맨 아래, 폴더 안은 Label 이름순.
    /// 작업이 없는 폴더는 만들지 않는다.
    static func folders(of jobs: [Job]) -> [JobFolder] {
        let mine = Self.jobs(in: .mine, from: jobs)
        var grouped: [String?: [Job]] = [:]
        for job in mine { grouped[job.project, default: []].append(job) }
        return grouped
            .map { JobFolder(project: $0.key, jobs: $0.value) }
            .sorted { lhs, rhs in
                switch (lhs.project, rhs.project) {
                case (nil, _): false
                case (_, nil): true
                case let (left?, right?): precedes(left, right)
                }
            }
    }

    /// 탭의 화면 순서(위에서 아래). 내 작업은 폴더 순서대로 펼친 것이다. 접힌 폴더도 순서에 든다.
    static func visualOrder(of tab: JobTab, in jobs: [Job]) -> [Job] {
        switch tab {
        case .mine: folders(of: jobs).flatMap(\.jobs)
        case .others: Self.jobs(in: .others, from: jobs)
        }
    }

    /// 보고 있던 작업이 탭에서 빠졌을 때 고를 작업: 이전 화면 순서에서 그 자리 다음(없으면 이전)
    /// 작업 중 지금도 탭에 있는 것. 그것도 없으면 지금 탭의 맨 위. 탭이 비면 nil.
    static func replacement(for removed: String, previousOrder: [String], currentOrder: [String]) -> String? {
        let current = Set(currentOrder)
        if let index = previousOrder.firstIndex(of: removed) {
            if let next = previousOrder[(index + 1)...].first(where: current.contains) { return next }
            if let previous = previousOrder[..<index].last(where: current.contains) { return previous }
        }
        return currentOrder.first
    }

    /// 대소문자를 무시한 이름순. 같으면 원래 글자로 순서를 정해 늘 같은 순서가 나오게 한다.
    private static func precedes(_ left: String, _ right: String) -> Bool {
        switch left.compare(right, options: .caseInsensitive) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: left < right
        }
    }
}
