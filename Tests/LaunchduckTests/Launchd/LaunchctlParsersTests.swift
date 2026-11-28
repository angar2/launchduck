// launchctl list·print·print-disabled 글자 파서의 단위 테스트(기록해 둔 글자만 쓴다)
import Foundation
import Testing
@testable import Launchduck

struct LaunchctlParsersTests {
    // MARK: list

    @Test func listReadsPidAndStatus() {
        let list = LaunchctlParsers.parseList(LaunchctlFixtures.list)
        #expect(list["test.keepalive.daemon"] == ListEntry(pid: 812, lastExitStatus: 0))
        #expect(list["test.calendar.job"] == ListEntry(pid: nil, lastExitStatus: 0))
        #expect(list["test.failing.job"] == ListEntry(pid: nil, lastExitStatus: 1))
        #expect(list["test.killed.job"] == ListEntry(pid: nil, lastExitStatus: -9))
        #expect(list["test.running.then.killed"] == ListEntry(pid: 4021, lastExitStatus: -15))
        #expect(list.count == 7)
    }

    @Test func listSkipsHeaderAndBrokenLines() {
        let text = "PID\tStatus\tLabel\ngarbage line\n12\t0\ttest.ok\n\n-\tx\ttest.badstatus\n"
        let list = LaunchctlParsers.parseList(text)
        #expect(list["test.ok"] == ListEntry(pid: 12, lastExitStatus: 0))
        #expect(list["test.badstatus"] == ListEntry(pid: nil, lastExitStatus: nil))
        #expect(list["Label"] == nil)
        #expect(list.count == 2)
    }

    @Test func listOfEmptyTextIsEmpty() {
        #expect(LaunchctlParsers.parseList("").isEmpty)
    }

    // MARK: print

    @Test func printReadsFourFieldsOfStoppedJob() {
        let detail = LaunchctlParsers.parsePrint(LaunchctlFixtures.printCalendar)
        #expect(detail == ServiceDetail(state: "not running", pid: nil, runs: 29, lastExitCode: 0))
    }

    @Test func printReadsPidOfRunningJob() {
        let detail = LaunchctlParsers.parsePrint(LaunchctlFixtures.printRunning)
        #expect(detail.state == "running")
        #expect(detail.pid == 812)
        #expect(detail.runs == 1)
    }

    @Test func neverExitedIsNoValue() {
        #expect(LaunchctlParsers.parsePrint(LaunchctlFixtures.printRunning).lastExitCode == nil)
        let never = LaunchctlParsers.parsePrint(LaunchctlFixtures.printNeverRan)
        #expect(never.runs == 0)
        #expect(never.lastExitCode == nil)
    }

    @Test func printIgnoresNestedBlocksEvenWhenTheyComeFirst() {
        let detail = LaunchctlParsers.parsePrint(LaunchctlFixtures.printNestedFirst)
        #expect(detail == ServiceDetail(state: "running", pid: 777, runs: 2, lastExitCode: 3))
    }

    @Test func printIgnoresNestedStateEvenWithoutTopLevelState() {
        // 맨 위 단계에 state가 없으면 안쪽 `state = active`를 대신 읽지 않고 비운다.
        let text = "gui/501/test.x = {\n\truns = 1\n\tcoalition = {\n\t\tstate = active\n\t}\n}\n"
        #expect(LaunchctlParsers.parsePrint(text).state == nil)
        #expect(LaunchctlParsers.parsePrint(text).runs == 1)
    }

    @Test func printFallsBackToLastExitStatusName() {
        let detail = LaunchctlParsers.parsePrint(LaunchctlFixtures.printOldExitName)
        #expect(detail.lastExitCode == 256)
        #expect(detail.runs == 4)
    }

    @Test func printLeavesMissingFieldsEmpty() {
        #expect(LaunchctlParsers.parsePrint(LaunchctlFixtures.printNoFields) == ServiceDetail())
        #expect(LaunchctlParsers.parsePrint("") == ServiceDetail())
        #expect(LaunchctlParsers.parsePrint("Bad request.\nCould not find service \"x\" in domain for user gui: 501\n") == ServiceDetail())
    }

    @Test func printWorksWithSpaceIndentation() {
        let text = "gui/501/test.s = {\n    state = running\n    pid = 55\n    runs = 3\n    last exit code = 0\n}\n"
        #expect(LaunchctlParsers.parsePrint(text) == ServiceDetail(state: "running", pid: 55, runs: 3, lastExitCode: 0))
    }

    // MARK: print-disabled

    @Test func printDisabledReadsDisabledAndEnabled() {
        let map = LaunchctlParsers.parsePrintDisabled(LaunchctlFixtures.printDisabled)
        #expect(map["test.switched.off"] == true)
        #expect(map["com.example.disabled.agent"] == true)
        #expect(map["test.calendar.job"] == false)
        #expect(map["test.keepalive.daemon"] == false)
        #expect(map["not.listed"] == nil)
        #expect(map.count == 4)
    }

    @Test func printDisabledReadsLegacyTrueFalse() {
        let map = LaunchctlParsers.parsePrintDisabled(LaunchctlFixtures.printDisabledLegacy)
        #expect(map == ["test.old.off": true, "test.old.on": false])
    }

    @Test func printDisabledIgnoresUnknownLines() {
        let text = "disabled services = {\n\t\"test.a\" => maybe\n\tnot a service line\n\t\"test.b\" => disabled\n}\n"
        #expect(LaunchctlParsers.parsePrintDisabled(text) == ["test.b": true])
        #expect(LaunchctlParsers.parsePrintDisabled("").isEmpty)
    }
}
