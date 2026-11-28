// 작업 저장소가 설정 파일·jobs.json·launchctl 상태를 화면 밖 스레드에서 읽는 입구
import Foundation

/// 파일 쪽 한 번 읽은 결과: 설정 파일과 앱 데이터.
struct JobFiles: Equatable, Sendable {
    var scan: LaunchAgentScan
    var appData: AppDataLoad
}

/// 저장소가 읽는 곳. 테스트는 가짜로 바꿔 끼운다.
protocol JobSourcing: Sendable {
    /// 설정 파일 폴더와 `jobs.json`을 읽는다.
    func loadFiles() async -> JobFiles
    /// `launchctl`로 상태를 읽는다. `detailLabels`만 `print`로 자세히 읽는다.
    func loadStatus(labels: [String], detailLabels: Set<String>) async throws -> LaunchdSnapshot
}

/// 실제 파일과 `/bin/launchctl`을 읽는 소스. `launchctl` 실행은 프로세스를 기다리므로 화면 스레드 밖에서 돈다.
struct JobSource: JobSourcing {
    var scanner: LaunchAgentScanner
    var appDataFile: AppDataFile
    var reader: LaunchctlStatusReader

    init(paths: AppPaths, reader: LaunchctlStatusReader = LaunchctlStatusReader()) {
        self.scanner = LaunchAgentScanner(directory: paths.launchAgentsDirectory)
        self.appDataFile = AppDataFile(url: paths.jobsFile)
        self.reader = reader
    }

    @concurrent
    func loadFiles() async -> JobFiles {
        JobFiles(scan: scanner.scan(), appData: appDataFile.load())
    }

    @concurrent
    func loadStatus(labels: [String], detailLabels: Set<String>) async throws -> LaunchdSnapshot {
        try reader.snapshot(labels: labels, detailLabels: detailLabels)
    }
}
