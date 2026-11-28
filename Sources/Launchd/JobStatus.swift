// launchd 상태를 화면 상태(꺼짐·실행 중·실패·완료됨·대기 중)로 판정하는 규칙
import Foundation

/// 상태 판정에 쓰는 launchd 쪽 값. 못 읽은 칸은 nil이다.
struct JobRuntime: Equatable, Sendable {
    /// `launchctl list`(또는 `print`)에 올라가 있는가.
    var isLoaded: Bool
    var pid: Int?
    /// 마지막 종료 코드. 한 번도 안 끝났으면 nil.
    var lastExitCode: Int?
    /// 실행 횟수(`print`의 `runs`). `list`에는 없어서 `print`를 읽은 작업만 값이 있다.
    var runs: Int?

    /// 아직 올라가 있지 않은 작업.
    static let notLoaded = JobRuntime(isLoaded: false, pid: nil, lastExitCode: nil, runs: nil)
}

extension LaunchdSnapshot {
    /// 상태 판정 입력. `print` 값을 먼저 쓰고, 없는 칸은 `list` 값으로 채운다.
    func runtime(for label: String) -> JobRuntime {
        let entry = loaded[label]
        let detail = details[label]
        return JobRuntime(
            isLoaded: entry != nil,
            pid: detail?.pid ?? entry?.pid,
            lastExitCode: detail?.lastExitCode ?? entry?.lastExitStatus,
            runs: detail?.runs)
    }
}

/// 화면에 보이는 작업 상태 다섯 가지.
enum JobStatus: Equatable, Sendable {
    case off
    case running(pid: Int)
    case failed(exitCode: Int)
    case completed
    case waiting

    /// 위에서부터 처음 맞는 것을 고른다.
    /// 1. 꺼짐 목록에 꺼짐으로 있거나 올라가 있지 않다 → 꺼짐
    /// 2. PID가 있다 → 실행 중
    /// 3. 마지막 종료 코드가 0이 아니다 → 마지막 실행 실패
    /// 4. 로그인 시 한 번 도는 작업이고 실행 횟수가 1 이상이다 → 완료됨
    /// 5. 그 밖 → 대기 중
    static func judge(isDisabled: Bool, runtime: JobRuntime, schedule: JobSchedule) -> JobStatus {
        if isDisabled || !runtime.isLoaded { return .off }
        if let pid = runtime.pid { return .running(pid: pid) }
        if let code = runtime.lastExitCode, code != 0 { return .failed(exitCode: code) }
        if schedule.kind == .atLogin, let runs = runtime.runs, runs >= 1 { return .completed }
        return .waiting
    }

    /// 화면 글자.
    var text: String {
        switch self {
        case .off: "꺼짐"
        case .running(let pid): "실행 중 · PID \(pid)"
        case .failed(let code): "마지막 실행 실패 (종료 코드 \(code))"
        case .completed: "완료됨"
        case .waiting: "대기 중"
        }
    }
}
