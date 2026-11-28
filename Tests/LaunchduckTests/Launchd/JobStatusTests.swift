// 상태 판정 5단계 우선순위와 화면 글자를 검증하는 단위 테스트
import Foundation
import Testing
@testable import Launchduck

struct JobStatusTests {
    private func judge(
        disabled: Bool = false,
        loaded: Bool = true,
        pid: Int? = nil,
        exit: Int? = nil,
        runs: Int? = nil,
        schedule: JobSchedule = .manualOnly
    ) -> JobStatus {
        JobStatus.judge(
            isDisabled: disabled,
            runtime: JobRuntime(isLoaded: loaded, pid: pid, lastExitCode: exit, runs: runs),
            schedule: schedule)
    }

    // MARK: 1. 꺼짐

    @Test func disabledIsOff() {
        #expect(judge(disabled: true) == .off)
    }

    @Test func notLoadedIsOff() {
        #expect(judge(loaded: false) == .off)
    }

    @Test func offBeatsEverythingBelow() {
        #expect(judge(disabled: true, pid: 100, exit: 1, runs: 5, schedule: .atLogin) == .off)
        #expect(judge(loaded: false, pid: 100, exit: 1, runs: 5, schedule: .atLogin) == .off)
    }

    // MARK: 2. 실행 중

    @Test func pidIsRunning() {
        #expect(judge(pid: 4321) == .running(pid: 4321))
    }

    @Test func runningBeatsFailureAndDone() {
        #expect(judge(pid: 7, exit: 1, runs: 3, schedule: .atLogin) == .running(pid: 7))
    }

    // MARK: 3. 마지막 실행 실패

    @Test func nonZeroExitIsFailed() {
        #expect(judge(exit: 1) == .failed(exitCode: 1))
        #expect(judge(exit: -9) == .failed(exitCode: -9))
        #expect(judge(exit: 256) == .failed(exitCode: 256))
    }

    @Test func failedBeatsDone() {
        #expect(judge(exit: 2, runs: 1, schedule: .atLogin) == .failed(exitCode: 2))
    }

    // MARK: 4. 완료됨

    @Test func loginJobThatRanIsDone() {
        #expect(judge(exit: 0, runs: 1, schedule: .atLogin) == .completed)
        #expect(judge(exit: nil, runs: 4, schedule: .atLogin) == .completed)
    }

    @Test func loginJobThatNeverRanIsWaiting() {
        #expect(judge(exit: nil, runs: 0, schedule: .atLogin) == .waiting)
    }

    @Test func loginJobWithUnknownRunsIsWaiting() {
        #expect(judge(exit: 0, runs: nil, schedule: .atLogin) == .waiting)
    }

    @Test func onlyLoginJobsCanBeDone() {
        #expect(judge(exit: 0, runs: 9, schedule: .keepAlive) == .waiting)
        #expect(judge(exit: 0, runs: 9, schedule: .interval(seconds: 600)) == .waiting)
        #expect(judge(exit: 0, runs: 9, schedule: .manualOnly) == .waiting)
        #expect(judge(exit: 0, runs: 9, schedule: JobSchedule(plist: ["StartCalendarInterval": ["Hour": 3, "Minute": 0]])) == .waiting)
    }

    // MARK: 5. 대기 중

    @Test func everythingElseIsWaiting() {
        #expect(judge() == .waiting)
        #expect(judge(exit: 0, runs: 12, schedule: .fileWatch) == .waiting)
    }

    // MARK: 화면 글자

    @Test func displayTexts() {
        #expect(JobStatus.off.text == "꺼짐")
        #expect(JobStatus.running(pid: 812).text == "실행 중 · PID 812")
        #expect(JobStatus.failed(exitCode: 1).text == "마지막 실행 실패 (종료 코드 1)")
        #expect(JobStatus.failed(exitCode: -9).text == "마지막 실행 실패 (종료 코드 -9)")
        #expect(JobStatus.completed.text == "완료됨")
        #expect(JobStatus.waiting.text == "대기 중")
    }

    // MARK: 기록해 둔 launchctl 글자에서 끝까지

    @Test func judgesFromRecordedLaunchctlText() throws {
        let runner = FakeLaunchctlRunner { args in
            switch args {
            case ["list"]: FakeLaunchctlRunner.ok(LaunchctlFixtures.list)
            case ["print-disabled", "gui/501"]: FakeLaunchctlRunner.ok(LaunchctlFixtures.printDisabled)
            case ["print", "gui/501/test.login.once"]: FakeLaunchctlRunner.ok(LaunchctlFixtures.printLoginDone)
            default: FakeLaunchctlRunner.fail(113, "not found")
            }
        }
        let reader = LaunchctlStatusReader(runner: runner, target: LaunchdTarget(uid: 501))
        let labels = ["test.keepalive.daemon", "test.calendar.job", "test.login.once",
                      "test.failing.job", "test.switched.off", "test.absent"]
        let snapshot = try reader.snapshot(labels: labels, detailLabels: ["test.login.once"])

        func status(_ label: String, _ schedule: JobSchedule) -> JobStatus {
            JobStatus.judge(isDisabled: snapshot.isDisabled(label), runtime: snapshot.runtime(for: label), schedule: schedule)
        }
        #expect(status("test.keepalive.daemon", .keepAlive) == .running(pid: 812))
        #expect(status("test.calendar.job", .interval(seconds: 3600)) == .waiting)
        #expect(status("test.login.once", .atLogin) == .completed)
        #expect(status("test.failing.job", .manualOnly) == .failed(exitCode: 1))
        #expect(status("test.switched.off", .manualOnly) == .off)
        #expect(status("test.absent", .manualOnly) == .off)
    }
}
