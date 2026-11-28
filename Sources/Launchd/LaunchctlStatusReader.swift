// 실행기와 파서를 묶어 launchd 상태를 한 곳에서 읽는 판독기(list 실패 시 print로 바꿔 읽는다)
import Foundation

/// 한 번 읽은 launchd 상태 전체.
struct LaunchdSnapshot: Equatable, Sendable {
    /// `launchctl list`에 올라와 있는 작업. `list`가 실패해 `print`로 바꿔 읽었으면 `print`가 성공한 작업이다.
    var loaded: [String: ListEntry]
    /// `print`로 자세히 읽은 작업(요청한 작업만).
    var details: [String: ServiceDetail]
    /// 꺼짐 목록: Label → 꺼짐 여부. 목록에 없는 작업은 켜짐으로 본다.
    var disabled: [String: Bool]
    /// `list`가 실패해 작업마다 `print`로 읽었는가.
    var usedPrintFallback: Bool

    func isLoaded(_ label: String) -> Bool { loaded[label] != nil }

    func isDisabled(_ label: String) -> Bool { disabled[label] ?? false }
}

struct LaunchctlStatusReader: Sendable {
    var runner: any LaunchctlRunning
    var target: LaunchdTarget

    init(runner: any LaunchctlRunning = LaunchctlRunner(), target: LaunchdTarget = LaunchdTarget()) {
        self.runner = runner
        self.target = target
    }

    /// `launchctl list`: 올라가 있는 작업마다 PID와 마지막 종료 상태.
    func list() throws -> [String: ListEntry] {
        let result = try runner.run(["list"])
        guard result.succeeded else { throw Self.failure(["list"], result) }
        return LaunchctlParsers.parseList(result.output)
    }

    /// `launchctl print gui/<uid>/<Label>`. launchd에 올라가 있지 않아 `print`가 실패하면 nil이다.
    func detail(of label: String) throws -> ServiceDetail? {
        let result = try runner.run(["print", target.service(label)])
        guard result.succeeded else { return nil }
        return LaunchctlParsers.parsePrint(result.output)
    }

    /// `launchctl print-disabled gui/<uid>`: Label → 꺼짐 여부.
    func disabled() throws -> [String: Bool] {
        let arguments = ["print-disabled", target.domain]
        let result = try runner.run(arguments)
        guard result.succeeded else { throw Self.failure(arguments, result) }
        return LaunchctlParsers.parsePrintDisabled(result.output)
    }

    /// 한 번에 읽는다. `list` 한 번 + `print-disabled` 한 번 + `detailLabels`에 든 작업만 `print`.
    /// `list`가 실패하면 `labels` 전체를 `print`로 읽어 올라가 있는지를 가린다.
    func snapshot(labels: [String], detailLabels: Set<String> = []) throws -> LaunchdSnapshot {
        let disabledMap = try disabled()
        do {
            let loaded = try list()
            var details: [String: ServiceDetail] = [:]
            for label in detailLabels where loaded[label] != nil {
                if let detail = try detail(of: label) { details[label] = detail }
            }
            return LaunchdSnapshot(loaded: loaded, details: details, disabled: disabledMap, usedPrintFallback: false)
        } catch let error as LaunchctlError {
            guard case .commandFailed = error else { throw error }
            var loaded: [String: ListEntry] = [:]
            var details: [String: ServiceDetail] = [:]
            for label in labels {
                guard let detail = try detail(of: label) else { continue }
                details[label] = detail
                loaded[label] = ListEntry(pid: detail.pid, lastExitStatus: detail.lastExitCode)
            }
            return LaunchdSnapshot(loaded: loaded, details: details, disabled: disabledMap, usedPrintFallback: true)
        }
    }

    private static func failure(_ arguments: [String], _ result: LaunchctlResult) -> LaunchctlError {
        let message = [result.errorOutput, result.output]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
        return .commandFailed(arguments: arguments, exitCode: result.exitCode, message: message)
    }
}
