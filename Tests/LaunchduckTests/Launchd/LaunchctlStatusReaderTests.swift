// 가짜 실행기로 판독기의 명령 인자·list 실패 대체·오류 처리를 검증하는 단위 테스트(실제 launchctl은 부르지 않는다)
import Foundation
import Testing
@testable import Launchduck

struct LaunchctlStatusReaderTests {
    private let target = LaunchdTarget(uid: 501)

    /// list·print-disabled·print를 기록해 둔 글자로 답하는 가짜 실행기.
    private func normalRunner(listFails: Bool = false) -> FakeLaunchctlRunner {
        FakeLaunchctlRunner { args in
            switch args {
            case ["list"]:
                return listFails ? FakeLaunchctlRunner.fail(1, "list: unsupported") : FakeLaunchctlRunner.ok(LaunchctlFixtures.list)
            case ["print-disabled", "gui/501"]:
                return FakeLaunchctlRunner.ok(LaunchctlFixtures.printDisabled)
            case ["print", "gui/501/test.calendar.job"]:
                return FakeLaunchctlRunner.ok(LaunchctlFixtures.printCalendar)
            case ["print", "gui/501/test.keepalive.daemon"]:
                return FakeLaunchctlRunner.ok(LaunchctlFixtures.printRunning)
            case ["print", "gui/501/test.login.once"]:
                return FakeLaunchctlRunner.ok(LaunchctlFixtures.printLoginDone)
            default:
                return FakeLaunchctlRunner.fail(113, "Could not find service in domain for user gui: 501")
            }
        }
    }

    // MARK: 명령 인자

    @Test func targetBuildsDomainAndService() {
        #expect(target.domain == "gui/501")
        #expect(target.service("test.a") == "gui/501/test.a")
        #expect(LaunchdTarget().domain == "gui/\(getuid())")
    }

    @Test func listUsesListCommand() throws {
        let runner = normalRunner()
        let list = try LaunchctlStatusReader(runner: runner, target: target).list()
        #expect(runner.calls == [["list"]])
        #expect(list["test.calendar.job"] != nil)
    }

    @Test func detailUsesPrintWithServiceTarget() throws {
        let runner = normalRunner()
        let detail = try LaunchctlStatusReader(runner: runner, target: target).detail(of: "test.calendar.job")
        #expect(runner.calls == [["print", "gui/501/test.calendar.job"]])
        #expect(detail?.runs == 29)
    }

    @Test func detailOfNotLoadedJobIsNil() throws {
        let reader = LaunchctlStatusReader(runner: normalRunner(), target: target)
        #expect(try reader.detail(of: "test.not.loaded") == nil)
    }

    @Test func disabledUsesPrintDisabledWithDomain() throws {
        let runner = normalRunner()
        let map = try LaunchctlStatusReader(runner: runner, target: target).disabled()
        #expect(runner.calls == [["print-disabled", "gui/501"]])
        #expect(map["test.switched.off"] == true)
    }

    // MARK: 오류

    @Test func listFailureThrowsWithMessage() {
        let runner = FakeLaunchctlRunner { _ in FakeLaunchctlRunner.fail(2, "boom") }
        let reader = LaunchctlStatusReader(runner: runner, target: target)
        #expect(throws: LaunchctlError.commandFailed(arguments: ["list"], exitCode: 2, message: "boom")) {
            try reader.list()
        }
    }

    @Test func cannotRunPropagates() {
        let runner = FakeLaunchctlRunner { _ in throw LaunchctlError.cannotRun("no such file") }
        let reader = LaunchctlStatusReader(runner: runner, target: target)
        #expect(throws: LaunchctlError.cannotRun("no such file")) {
            try reader.snapshot(labels: ["test.a"])
        }
    }

    // MARK: 한 번에 읽기

    @Test func snapshotReadsListDisabledAndRequestedDetailsOnly() throws {
        let runner = normalRunner()
        let reader = LaunchctlStatusReader(runner: runner, target: target)
        let snapshot = try reader.snapshot(
            labels: ["test.calendar.job", "test.login.once", "test.keepalive.daemon"],
            detailLabels: ["test.login.once"])
        // list 한 번, print-disabled 한 번, 요청한 작업 하나의 print 한 번
        #expect(runner.calls.count == 3)
        #expect(runner.calls.filter { $0 == ["list"] }.count == 1)
        #expect(runner.calls.contains(["print", "gui/501/test.login.once"]))
        #expect(!snapshot.usedPrintFallback)
        #expect(snapshot.details.keys.sorted() == ["test.login.once"])
        #expect(snapshot.isLoaded("test.calendar.job"))
        #expect(!snapshot.isLoaded("test.nope"))
        #expect(snapshot.runtime(for: "test.login.once") == JobRuntime(isLoaded: true, pid: nil, lastExitCode: 0, runs: 1))
        #expect(snapshot.runtime(for: "test.keepalive.daemon") == JobRuntime(isLoaded: true, pid: 812, lastExitCode: 0, runs: nil))
        #expect(snapshot.runtime(for: "test.nope") == .notLoaded)
    }

    @Test func snapshotSkipsPrintForJobsNotInList() throws {
        let runner = normalRunner()
        let reader = LaunchctlStatusReader(runner: runner, target: target)
        let snapshot = try reader.snapshot(labels: ["test.ghost"], detailLabels: ["test.ghost"])
        #expect(!runner.calls.contains { $0.first == "print" })
        #expect(snapshot.details.isEmpty)
    }

    @Test func snapshotDisabledDefaultsToEnabled() throws {
        let snapshot = try LaunchctlStatusReader(runner: normalRunner(), target: target).snapshot(labels: [])
        #expect(snapshot.isDisabled("test.switched.off"))
        #expect(!snapshot.isDisabled("test.calendar.job"))
        #expect(!snapshot.isDisabled("test.unlisted"))
    }

    @Test func snapshotFallsBackToPrintWhenListFails() throws {
        let runner = normalRunner(listFails: true)
        let reader = LaunchctlStatusReader(runner: runner, target: target)
        let snapshot = try reader.snapshot(labels: ["test.calendar.job", "test.keepalive.daemon", "test.not.loaded"])
        #expect(snapshot.usedPrintFallback)
        #expect(snapshot.isLoaded("test.calendar.job"))
        #expect(snapshot.isLoaded("test.keepalive.daemon"))
        #expect(!snapshot.isLoaded("test.not.loaded"))
        // 대체 읽기에서는 모든 작업의 print 값이 들어 있다.
        #expect(snapshot.runtime(for: "test.keepalive.daemon").pid == 812)
        #expect(snapshot.runtime(for: "test.calendar.job").runs == 29)
        #expect(runner.calls.filter { $0.first == "print" }.count == 3)
    }

    @Test func snapshotFailsWhenPrintDisabledFails() {
        let runner = FakeLaunchctlRunner { args in
            args.first == "print-disabled" ? FakeLaunchctlRunner.fail(1, "nope") : FakeLaunchctlRunner.ok(LaunchctlFixtures.list)
        }
        let reader = LaunchctlStatusReader(runner: runner, target: target)
        #expect(throws: LaunchctlError.commandFailed(arguments: ["print-disabled", "gui/501"], exitCode: 1, message: "nope")) {
            try reader.snapshot(labels: [])
        }
    }

    // MARK: 실제 실행기는 실행 파일이 없으면 오류만 낸다(launchctl을 부르지 않는다)

    @Test func realRunnerReportsMissingExecutable() {
        let runner = LaunchctlRunner(executablePath: "/nonexistent/launchduck-no-such-binary")
        #expect(throws: LaunchctlError.self) {
            try runner.run(["list"])
        }
    }

    @Test func realRunnerCapturesExitCodeStdoutAndStderr() throws {
        // launchctl 대신 /bin/sh로 실행기의 입출력 수집만 확인한다.
        let runner = LaunchctlRunner(executablePath: "/bin/sh")
        let result = try runner.run(["-c", "echo out; echo err 1>&2; exit 3"])
        #expect(result.exitCode == 3)
        #expect(result.output == "out\n")
        #expect(result.errorOutput == "err\n")
        #expect(!result.succeeded)
    }

    @Test func realRunnerHandlesLargeOutputOnBothPipes() throws {
        let runner = LaunchctlRunner(executablePath: "/bin/sh")
        let result = try runner.run(["-c", "yes e | head -c 300000 1>&2; yes o | head -c 300000"])
        #expect(result.output.utf8.count == 300_000)
        #expect(result.errorOutput.utf8.count == 300_000)
    }
}
