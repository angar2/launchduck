// 조작 명령 순서·재시도·오류 문장의 단위 테스트. 실제 launchctl은 부르지 않고 가짜 실행기만 쓴다
import Foundation
import Testing
@testable import Launchduck

struct JobControllerTests {
    private let label = "local.launchduck.test.unit"
    private let file = URL(fileURLWithPath: "/tmp/agents/local.launchduck.test.unit.plist")

    private func controller(_ runner: FakeLaunchctlRunner, attempts: Int = 10) -> LaunchctlJobController {
        LaunchctlJobController(runner: runner, target: LaunchdTarget(uid: 501), bootstrapAttempts: attempts, retryDelay: .zero)
    }

    // MARK: 끄기

    @Test func turnOffDisablesThenBootsOut() async throws {
        let runner = FakeLaunchctlRunner { _ in FakeLaunchctlRunner.ok("") }
        try await controller(runner).turnOff(label: label)
        #expect(runner.calls == [
            ["disable", "gui/501/\(label)"],
            ["bootout", "gui/501/\(label)"],
        ])
    }

    @Test func turnOffTreatsAlreadyDownAsSuccess() async throws {
        let runner = FakeLaunchctlRunner { arguments in
            arguments.first == "bootout" ? FakeLaunchctlRunner.fail(3, "Boot-out failed: 3: No such process") : FakeLaunchctlRunner.ok("")
        }
        try await controller(runner).turnOff(label: label)
        #expect(runner.calls.count == 2)
    }

    @Test func turnOffStopsWhenDisableFails() async {
        let runner = FakeLaunchctlRunner { _ in FakeLaunchctlRunner.fail(1, "Disable failed") }
        await #expect(throws: LaunchctlError.commandFailed(arguments: ["disable", "gui/501/\(label)"], exitCode: 1, message: "Disable failed")) {
            try await controller(runner).turnOff(label: label)
        }
        // disable이 실패하면 bootout까지 가지 않는다.
        #expect(runner.calls.count == 1)
    }

    @Test func turnOffSurfacesOtherBootoutFailures() async {
        let runner = FakeLaunchctlRunner { arguments in
            arguments.first == "bootout" ? FakeLaunchctlRunner.fail(5, "Boot-out failed: 5: Input/output error") : FakeLaunchctlRunner.ok("")
        }
        await #expect(throws: LaunchctlError.self) {
            try await controller(runner).turnOff(label: label)
        }
    }

    // MARK: 켜기

    @Test func turnOnEnablesThenBootstraps() async throws {
        let runner = FakeLaunchctlRunner { arguments in
            arguments.first == "print" ? FakeLaunchctlRunner.fail(113, "Could not find service") : FakeLaunchctlRunner.ok("")
        }
        try await controller(runner).turnOn(label: label, fileURL: file)
        #expect(runner.calls == [
            ["enable", "gui/501/\(label)"],
            ["print", "gui/501/\(label)"],
            ["bootstrap", "gui/501", file.path],
        ])
    }

    @Test func turnOnSkipsBootstrapWhenAlreadyLoaded() async throws {
        let runner = FakeLaunchctlRunner { _ in FakeLaunchctlRunner.ok("") }
        try await controller(runner).turnOn(label: label, fileURL: file)
        #expect(runner.calls.map { $0[0] } == ["enable", "print"])
    }

    @Test func turnOnRetriesBootstrapUntilItSucceeds() async throws {
        let counter = Counter()
        let runner = FakeLaunchctlRunner { arguments in
            switch arguments.first {
            case "print": return FakeLaunchctlRunner.fail(113, "Could not find service")
            case "bootstrap": return counter.next() < 3 ? FakeLaunchctlRunner.fail(5, "Bootstrap failed: 5: Input/output error") : FakeLaunchctlRunner.ok("")
            default: return FakeLaunchctlRunner.ok("")
            }
        }
        try await controller(runner).turnOn(label: label, fileURL: file)
        #expect(runner.calls.filter { $0[0] == "bootstrap" }.count == 3)
    }

    @Test func turnOnGivesUpAfterAllAttemptsWithTheLastMessage() async {
        let runner = FakeLaunchctlRunner { arguments in
            switch arguments.first {
            case "print": return FakeLaunchctlRunner.fail(113, "Could not find service")
            case "bootstrap": return FakeLaunchctlRunner.fail(5, "Bootstrap failed: 5: Input/output error")
            default: return FakeLaunchctlRunner.ok("")
            }
        }
        await #expect(throws: LaunchctlError.commandFailed(arguments: ["bootstrap", "gui/501", file.path], exitCode: 5, message: "Bootstrap failed: 5: Input/output error")) {
            try await controller(runner, attempts: 4).turnOn(label: label, fileURL: file)
        }
        #expect(runner.calls.filter { $0[0] == "bootstrap" }.count == 4)
    }

    @Test func turnOnStopsWhenEnableFails() async {
        let runner = FakeLaunchctlRunner { _ in FakeLaunchctlRunner.fail(1, "Enable failed") }
        await #expect(throws: LaunchctlError.self) {
            try await controller(runner).turnOn(label: label, fileURL: file)
        }
        #expect(runner.calls.count == 1)
    }

    @Test func turnOnDoesNotRetryWhenLaunchctlCannotRun() async {
        let runner = FakeLaunchctlRunner { arguments in
            if arguments.first == "enable" { return FakeLaunchctlRunner.ok("") }
            throw LaunchctlError.cannotRun("no such file")
        }
        await #expect(throws: LaunchctlError.cannotRun("no such file")) {
            try await controller(runner).turnOn(label: label, fileURL: file)
        }
        #expect(runner.calls.count == 2)
    }

    // MARK: 다시 올리기

    @Test func reloadBootsOutThenBootstraps() async throws {
        let runner = FakeLaunchctlRunner { _ in FakeLaunchctlRunner.ok("") }
        try await controller(runner).reload(label: label, fileURL: file)
        #expect(runner.calls == [
            ["bootout", "gui/501/\(label)"],
            ["bootstrap", "gui/501", file.path],
        ])
    }

    @Test func reloadNeverTouchesTheDisabledRecord() async throws {
        let runner = FakeLaunchctlRunner { _ in FakeLaunchctlRunner.ok("") }
        try await controller(runner).reload(label: label, fileURL: file)
        #expect(!runner.calls.contains { $0.first == "enable" || $0.first == "disable" })
    }

    @Test func reloadTreatsAlreadyDownAsSuccessAndStillBootstraps() async throws {
        let runner = FakeLaunchctlRunner { arguments in
            arguments.first == "bootout" ? FakeLaunchctlRunner.fail(3, "Boot-out failed: 3: No such process") : FakeLaunchctlRunner.ok("")
        }
        try await controller(runner).reload(label: label, fileURL: file)
        #expect(runner.calls.map { $0[0] } == ["bootout", "bootstrap"])
    }

    @Test func reloadStopsWhenBootoutFailsForAnotherReason() async {
        let runner = FakeLaunchctlRunner { arguments in
            arguments.first == "bootout" ? FakeLaunchctlRunner.fail(5, "Boot-out failed: 5: Input/output error") : FakeLaunchctlRunner.ok("")
        }
        await #expect(throws: LaunchctlError.self) {
            try await controller(runner).reload(label: label, fileURL: file)
        }
        #expect(runner.calls.count == 1)
    }

    @Test func reloadRetriesBootstrapWhileItIsStillGoingDown() async throws {
        let counter = Counter()
        let runner = FakeLaunchctlRunner { arguments in
            if arguments.first == "bootstrap", counter.next() < 3 { return FakeLaunchctlRunner.fail(5, "Bootstrap failed: 5: Input/output error") }
            return FakeLaunchctlRunner.ok("")
        }
        try await controller(runner).reload(label: label, fileURL: file)
        #expect(runner.calls.filter { $0[0] == "bootstrap" }.count == 3)
    }

    @Test func reloadGivesUpWithTheLastBootstrapMessage() async {
        let runner = FakeLaunchctlRunner { arguments in
            arguments.first == "bootstrap" ? FakeLaunchctlRunner.fail(5, "Bootstrap failed: 5: Input/output error") : FakeLaunchctlRunner.ok("")
        }
        await #expect(throws: LaunchctlError.commandFailed(arguments: ["bootstrap", "gui/501", file.path], exitCode: 5, message: "Bootstrap failed: 5: Input/output error")) {
            try await controller(runner, attempts: 3).reload(label: label, fileURL: file)
        }
    }

    // MARK: 지금 실행·다시 시작

    @Test func runNowKickstarts() async throws {
        let runner = FakeLaunchctlRunner { _ in FakeLaunchctlRunner.ok("") }
        try await controller(runner).runNow(label: label)
        #expect(runner.calls == [["kickstart", "gui/501/\(label)"]])
    }

    @Test func restartKickstartsWithKill() async throws {
        let runner = FakeLaunchctlRunner { _ in FakeLaunchctlRunner.ok("") }
        try await controller(runner).restart(label: label)
        #expect(runner.calls == [["kickstart", "-k", "gui/501/\(label)"]])
    }

    @Test func runNowSurfacesTheLaunchctlSentence() async {
        let runner = FakeLaunchctlRunner { _ in
            FakeLaunchctlRunner.fail(113, "Could not find service \"\(label)\" in domain for user gui: 501\n")
        }
        do {
            try await controller(runner).runNow(label: label)
            Issue.record("실패해야 한다")
        } catch let error as LaunchctlError {
            #expect(error.toastText == "Could not find service \"\(label)\" in domain for user gui: 501")
        } catch {
            Issue.record("다른 오류: \(error)")
        }
    }

    // MARK: 오류 글자

    @Test func toastTextFallsBackToExitCodeWhenMessageIsEmpty() {
        #expect(LaunchctlError.commandFailed(arguments: ["x"], exitCode: 7, message: "").toastText == "launchctl이 종료 코드 7로 끝났어요")
        #expect(LaunchctlError.cannotRun("boom").toastText.contains("boom"))
    }

    @Test func errorOutputWinsOverStandardOutput() async {
        let runner = FakeLaunchctlRunner { _ in LaunchctlResult(exitCode: 2, output: "stdout text", errorOutput: "stderr text") }
        do {
            try await controller(runner).runNow(label: label)
            Issue.record("실패해야 한다")
        } catch let error as LaunchctlError {
            #expect(error.toastText == "stderr text")
        } catch {
            Issue.record("다른 오류: \(error)")
        }
    }
}

/// 가짜 실행기 안에서 호출 횟수를 세는 작은 도우미.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }
}
