// 설정 파일 고쳐 쓰기(링크 막기·처음 한 번 백업·일정 키만 바꾸기·종류 바꾸면 다른 키 지우기·요일 모양)의 단위 테스트. 임시 폴더만 쓴다
import Foundation
import Testing
@testable import Launchduck

private struct WriterSandbox {
    let root: URL
    var agents: URL { root.appendingPathComponent("agents", isDirectory: true) }
    var backups: URL { root.appendingPathComponent("backups", isDirectory: true) }
    var writer: ScheduleWriter { ScheduleWriter(backupsDirectory: backups) }

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-schedule-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
    }

    @discardableResult
    func plist(_ label: String, _ extra: [String: Any], format: PropertyListSerialization.PropertyListFormat = .xml) throws -> URL {
        var dict = extra
        dict["Label"] = label
        let url = agents.appendingPathComponent("\(label).plist")
        try PropertyListSerialization.data(fromPropertyList: dict, format: format, options: 0).write(to: url)
        return url
    }

    func read(_ url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    func definition(_ url: URL) throws -> JobDefinition {
        try #require(LaunchAgentScanner.read(url))
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

private var base: [String: Any] { [
    "ProgramArguments": ["/bin/sh", "-c", "echo hi"],
    "StandardOutPath": "/tmp/x.log",
    "RunAtLoad": false,
    "ThrottleInterval": 30,
    "EnvironmentVariables": ["PATH": "/usr/bin", "N": "1"],
    "StartCalendarInterval": ["Hour": 3, "Minute": 17],
] }

struct ScheduleWriterTests {
    private let label = "local.launchduck.test.writer"

    @Test func weekdaysWrittenAsOneDictPerDayAndOtherKeysUntouched() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let url = try box.plist(label, base)

        try box.writer.apply(.fixedTime(FixedTime(hour: 4, minute: 30, weekdays: [5, 1, 3])), to: url, label: label)

        let result = try box.read(url)
        let calendar = try #require(result["StartCalendarInterval"] as? [[String: Int]])
        #expect(calendar == [["Hour": 4, "Minute": 30, "Weekday": 1], ["Hour": 4, "Minute": 30, "Weekday": 3], ["Hour": 4, "Minute": 30, "Weekday": 5]])
        #expect(result["ProgramArguments"] as? [String] == ["/bin/sh", "-c", "echo hi"])
        #expect(result["StandardOutPath"] as? String == "/tmp/x.log")
        #expect(result["RunAtLoad"] as? Bool == false)
        #expect(result["ThrottleInterval"] as? Int == 30)
        #expect(result["EnvironmentVariables"] as? [String: String] == ["PATH": "/usr/bin", "N": "1"])
        #expect(result["Label"] as? String == label)
        #expect(Set(result.keys) == Set(base.keys).union(["Label"]))
    }

    @Test func allSevenDaysWrittenAsOneDictWithoutWeekday() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let url = try box.plist(label, base)

        try box.writer.apply(.fixedTime(FixedTime(hour: 7, minute: 0, weekdays: JobSchedule.allWeekdays)), to: url, label: label)

        let calendar = try #require(try box.read(url)["StartCalendarInterval"] as? [String: Int])
        #expect(calendar == ["Hour": 7, "Minute": 0])
    }

    @Test func switchingToIntervalRemovesCalendarKey() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let url = try box.plist(label, base)

        try box.writer.apply(.interval(seconds: 1800), to: url, label: label)

        let result = try box.read(url)
        #expect(result["StartInterval"] as? Int == 1800)
        #expect(result["StartCalendarInterval"] == nil)
        #expect(result["ThrottleInterval"] as? Int == 30)
    }

    @Test func switchingToFixedTimeRemovesIntervalKey() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        var intervalBase = base
        intervalBase["StartCalendarInterval"] = nil
        intervalBase["StartInterval"] = 3600
        let url = try box.plist(label, intervalBase)

        try box.writer.apply(.fixedTime(FixedTime(hour: 9, minute: 5, weekdays: [1, 2, 3, 4, 5])), to: url, label: label)

        let result = try box.read(url)
        #expect(result["StartInterval"] == nil)
        #expect(result["StartCalendarInterval"] is [Any])
    }

    @Test func writtenFileReadsBackAsTheSameScheduleText() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let url = try box.plist(label, base)

        try box.writer.apply(.fixedTime(FixedTime(hour: 16, minute: 30, weekdays: [1, 3, 5])), to: url, label: label)
        #expect(try box.definition(url).schedule.text == "월·수·금요일 오후 4:30")
        #expect(try box.definition(url).schedule.isEditable)

        try box.writer.apply(.interval(seconds: 7200), to: url, label: label)
        #expect(try box.definition(url).schedule.text == "2시간마다")
    }

    @Test func firstEditBacksUpTheOriginalAndLaterEditsKeepIt() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let url = try box.plist(label, base)
        let original = try Data(contentsOf: url)
        let backup = box.backups.appendingPathComponent("\(label).plist")

        try box.writer.apply(.interval(seconds: 600), to: url, label: label)
        #expect(try Data(contentsOf: backup) == original)

        try box.writer.apply(.interval(seconds: 1200), to: url, label: label)
        #expect(try Data(contentsOf: backup) == original)
        #expect(try box.read(url)["StartInterval"] as? Int == 1200)
    }

    @Test func symbolicLinkIsRefusedAndNothingChanges() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let target = try box.plist("local.launchduck.test.target", base)
        let link = box.agents.appendingPathComponent("\(label).plist")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let before = try Data(contentsOf: target)

        #expect(throws: ScheduleWriteError.symbolicLink) {
            try box.writer.apply(.interval(seconds: 600), to: link, label: label)
        }
        #expect(try Data(contentsOf: target) == before)
        #expect(!FileManager.default.fileExists(atPath: box.backups.path))
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil)
    }

    @Test func binaryOriginalIsRewrittenAsXML() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let url = try box.plist(label, base, format: .binary)

        try box.writer.apply(.interval(seconds: 600), to: url, label: label)

        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.hasPrefix("<?xml"))
    }

    @Test func noTemporaryFileIsLeftBehind() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let url = try box.plist(label, base)

        try box.writer.apply(.interval(seconds: 600), to: url, label: label)

        let names = try FileManager.default.contentsOfDirectory(atPath: box.agents.path)
        #expect(names == ["\(label).plist"])
    }

    @Test func permissionsAreKept() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let url = try box.plist(label, base)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)

        try box.writer.apply(.interval(seconds: 600), to: url, label: label)

        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
    }

    @Test func invalidValuesAreRejectedBeforeAnyWrite() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let url = try box.plist(label, base)
        let before = try Data(contentsOf: url)

        #expect(throws: ScheduleWriteError.invalid(ToastMessage.pickWeekdays)) {
            try box.writer.apply(.fixedTime(FixedTime(hour: 7, minute: 0, weekdays: [])), to: url, label: label)
        }
        #expect(throws: ScheduleWriteError.self) {
            try box.writer.apply(.fixedTime(FixedTime(hour: 24, minute: 0, weekdays: [1])), to: url, label: label)
        }
        #expect(throws: ScheduleWriteError.self) {
            try box.writer.apply(.interval(seconds: 0), to: url, label: label)
        }
        #expect(try Data(contentsOf: url) == before)
        #expect(!FileManager.default.fileExists(atPath: box.backups.path))
    }

    @Test func missingOrBrokenFileIsUnreadable() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let missing = box.agents.appendingPathComponent("nope.plist")
        #expect(throws: ScheduleWriteError.self) {
            try box.writer.apply(.interval(seconds: 600), to: missing, label: label)
        }
        let broken = box.agents.appendingPathComponent("broken.plist")
        try Data("not a plist".utf8).write(to: broken)
        #expect(throws: ScheduleWriteError.self) {
            try box.writer.apply(.interval(seconds: 600), to: broken, label: label)
        }
        #expect(try Data(contentsOf: broken) == Data("not a plist".utf8))
    }

    @Test func labelWithSlashCannotEscapeTheBackupFolder() throws {
        let box = try WriterSandbox()
        defer { box.cleanUp() }
        let url = try box.plist(label, base)
        let before = try Data(contentsOf: url)

        #expect(throws: ScheduleWriteError.self) {
            try box.writer.apply(.interval(seconds: 600), to: url, label: "../evil")
        }
        #expect(try Data(contentsOf: url) == before)
    }
}
