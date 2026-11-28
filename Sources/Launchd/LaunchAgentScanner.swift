// LaunchAgents 폴더의 설정 파일(*.plist)을 읽어 작업 목록을 만드는 읽기 전용 스캐너
import Foundation

/// 폴더 읽기 결과: 읽은 작업과, 읽지 못한 설정 파일 이름.
struct LaunchAgentScan: Equatable, Sendable {
    var jobs: [JobDefinition]
    var unreadable: [String]
}

struct LaunchAgentScanner: Sendable {
    var directory: URL

    /// 기본 폴더는 `~/Library/LaunchAgents`다. 테스트는 임시 폴더를 넘긴다.
    init(directory: URL = URL(fileURLWithPath: NSHomeDirectory() + "/Library/LaunchAgents", isDirectory: true)) {
        self.directory = directory
    }

    /// 폴더 안 `*.plist`를 모두 읽는다. 폴더가 없으면 빈 결과다. Label 순(대소문자 무시)으로 정렬한다.
    func scan() -> LaunchAgentScan {
        let fileManager = FileManager.default
        let names = ((try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".plist") }
            .sorted()
        var jobs: [JobDefinition] = []
        var unreadable: [String] = []
        for name in names {
            let url = directory.appendingPathComponent(name)
            if let job = Self.read(url) {
                jobs.append(job)
            } else {
                unreadable.append(name)
            }
        }
        jobs.sort { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
        return LaunchAgentScan(jobs: jobs, unreadable: unreadable)
    }

    /// 설정 파일 하나를 읽는다. 읽을 수 없거나 최상위가 사전이 아니면 nil.
    static func read(_ url: URL) -> JobDefinition? {
        guard let data = FileManager.default.contents(atPath: url.path),
              let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let dict = object as? [String: Any] else { return nil }
        let isLink = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink ?? false
        return JobDefinition(plist: dict, fileURL: url, isSymbolicLink: isLink)
    }
}
