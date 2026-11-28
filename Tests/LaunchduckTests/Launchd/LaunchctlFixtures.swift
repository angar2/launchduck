// 기록해 둔 launchctl 출력(가짜 이름으로 바꾼 것)과 테스트용 가짜 실행기
import Foundation
@testable import Launchduck

/// 실제 macOS 26.6.2 출력 모양을 따르되 작업 이름·경로는 가짜다. 들여쓰기는 실제처럼 탭이다.
enum LaunchctlFixtures {
    private static func text(_ lines: [String]) -> String { lines.joined(separator: "\n") + "\n" }

    /// `launchctl list`
    static let list = text([
        "PID\tStatus\tLabel",
        "812\t0\ttest.keepalive.daemon",
        "-\t0\ttest.calendar.job",
        "-\t0\ttest.login.once",
        "-\t1\ttest.failing.job",
        "-\t-9\ttest.killed.job",
        "4021\t-15\ttest.running.then.killed",
        "-\t0\tcom.example.helper.5A4B3C2D-0000-0000-0000-000000000000",
    ])

    /// `launchctl print gui/501/test.calendar.job` (한 번 돌고 끝난 일정 작업, 안쪽 블록 포함)
    static let printCalendar = text([
        "gui/501/test.calendar.job = {",
        "\tactive count = 0",
        "\tpath = /Users/tester/Library/LaunchAgents/test.calendar.job.plist",
        "\ttype = LaunchAgent",
        "\tstate = not running",
        "",
        "\tprogram = /usr/bin/python3",
        "\targuments = {",
        "\t\t/usr/bin/python3",
        "\t\t/Users/tester/work/collect.py",
        "\t}",
        "",
        "\tworking directory = /Users/tester/work",
        "",
        "\tdomain = gui/501 [100024]",
        "\tasid = 100024",
        "\tminimum runtime = 10",
        "\texit timeout = 5",
        "\truns = 29",
        "\tlast exit code = 0",
        "",
        "\tevent triggers = {",
        "\t\ttest.calendar.job.268435472 => {",
        "\t\t\tkeepalive = 0",
        "\t\t\tservice = test.calendar.job",
        "\t\t\tstream = com.apple.launchd.calendarinterval",
        "\t\t}",
        "\t}",
        "}",
    ])

    /// 상시 유지 작업이 돌고 있는 `print` (`pid`가 `runs`보다 뒤에 나오고, 안쪽 블록에도 `state`가 있다)
    static let printRunning = text([
        "gui/501/test.keepalive.daemon = {",
        "\tactive count = 1",
        "\tpath = /Users/tester/Library/LaunchAgents/test.keepalive.daemon.plist",
        "\ttype = LaunchAgent",
        "\tstate = running",
        "",
        "\tprogram = /usr/local/bin/daemon",
        "\tdomain = gui/501 [100024]",
        "\truns = 1",
        "\tpid = 812",
        "\tlast exit code = (never exited)",
        "",
        "\tresource coalition = {",
        "\t\tID = 1146",
        "\t\ttype = resource",
        "\t\tstate = active",
        "\t\tactive count = 1",
        "\t\tname = test.keepalive.daemon",
        "\t}",
        "",
        "\tjetsam coalition = {",
        "\t\tID = 1147",
        "\t\ttype = jetsam",
        "\t\tstate = active",
        "\t\tactive count = 1",
        "\t\tname = test.keepalive.daemon",
        "\t}",
        "}",
    ])

    /// 로그인 시 한 번 돌고 끝난 작업의 `print`
    static let printLoginDone = text([
        "gui/501/test.login.once = {",
        "\tactive count = 0",
        "\tstate = not running",
        "",
        "\truns = 1",
        "\tlast exit code = 0",
        "",
        "\tresource coalition = {",
        "\t\tID = 1146",
        "\t\tstate = active",
        "\t}",
        "}",
    ])

    /// 올라간 뒤 한 번도 안 돈 작업의 `print`
    static let printNeverRan = text([
        "gui/501/test.never.ran = {",
        "\tactive count = 0",
        "\tstate = not running",
        "\truns = 0",
        "\tlast exit code = (never exited)",
        "}",
    ])

    /// 안쪽 블록의 `runs`가 맨 위 `runs`보다 먼저 나와도 맨 위 값만 읽는지 보는 가공 자료
    static let printNestedFirst = text([
        "gui/501/test.nested = {",
        "\tsub block = {",
        "\t\tstate = active",
        "\t\truns = 99",
        "\t\tpid = 1",
        "\t}",
        "\tstate = running",
        "\truns = 2",
        "\tpid = 777",
        "\tlast exit code = 3",
        "}",
    ])

    /// 다른 이름(`last exit status`)을 쓰는 형식
    static let printOldExitName = text([
        "gui/501/test.old = {",
        "\tstate = not running",
        "\truns = 4",
        "\tlast exit status = 256",
        "}",
    ])

    /// 칸이 하나도 없는 `print`
    static let printNoFields = text([
        "gui/501/test.empty = {",
        "\tpath = /nowhere.plist",
        "}",
    ])

    /// `launchctl print-disabled gui/501` (맨 앞 빈 줄, 탭 들여쓰기, `=> disabled|enabled`)
    static let printDisabled = "\n" + text([
        "\tdisabled services = {",
        "\t\t\"com.example.disabled.agent\" => disabled",
        "\t\t\"test.calendar.job\" => enabled",
        "\t\t\"test.switched.off\" => disabled",
        "\t\t\"test.keepalive.daemon\" => enabled",
        "\t}",
        "",
    ])

    /// 옛 형식(`true`/`false`)
    static let printDisabledLegacy = text([
        "disabled services = {",
        "\t\"test.old.off\" => true",
        "\t\"test.old.on\" => false",
        "}",
    ])
}

/// 호출한 인자를 기록하고 미리 정해 둔 결과를 돌려주는 가짜 실행기.
final class FakeLaunchctlRunner: LaunchctlRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [[String]] = []
    private let handler: @Sendable ([String]) throws -> LaunchctlResult

    init(_ handler: @escaping @Sendable ([String]) throws -> LaunchctlResult) {
        self.handler = handler
    }

    var calls: [[String]] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func run(_ arguments: [String]) throws -> LaunchctlResult {
        lock.lock()
        recorded.append(arguments)
        lock.unlock()
        return try handler(arguments)
    }

    static func ok(_ output: String) -> LaunchctlResult {
        LaunchctlResult(exitCode: 0, output: output, errorOutput: "")
    }

    static func fail(_ code: Int32, _ message: String) -> LaunchctlResult {
        LaunchctlResult(exitCode: code, output: "", errorOutput: message)
    }
}
