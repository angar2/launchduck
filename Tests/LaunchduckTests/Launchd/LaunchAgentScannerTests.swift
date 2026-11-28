// 임시 폴더의 설정 파일을 읽는 스캐너의 단위 테스트(실제 LaunchAgents 폴더는 읽지 않는다)
import Foundation
import Testing
@testable import Launchduck

struct LaunchAgentScannerTests {
    /// 테스트마다 새 임시 폴더를 만든다.
    private func makeDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-scan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func write(_ plist: [String: Any], named name: String, in dir: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: dir.appendingPathComponent(name))
    }

    @Test func readsEachScheduleKind() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(["Label": "test.daily", "StartCalendarInterval": ["Hour": 7, "Minute": 0]], named: "test.daily.plist", in: dir)
        try write(["Label": "test.every", "StartInterval": 1800], named: "test.every.plist", in: dir)
        try write(["Label": "test.alive", "KeepAlive": true], named: "test.alive.plist", in: dir)
        try write(["Label": "test.watch", "WatchPaths": ["/tmp/x"]], named: "test.watch.plist", in: dir)
        try write(["Label": "test.login", "RunAtLoad": true], named: "test.login.plist", in: dir)

        let scan = LaunchAgentScanner(directory: dir).scan()
        #expect(scan.unreadable.isEmpty)
        let texts = Dictionary(uniqueKeysWithValues: scan.jobs.map { ($0.label, $0.schedule.text) })
        #expect(texts == [
            "test.daily": "매일 오전 7:00",
            "test.every": "30분마다",
            "test.alive": "상시 유지",
            "test.watch": "파일이 바뀌면",
            "test.login": "로그인 시",
        ])
        #expect(scan.jobs.first { $0.label == "test.daily" }?.schedule.isEditable == true)
        #expect(scan.jobs.first { $0.label == "test.alive" }?.schedule.isEditable == false)
    }

    @Test func emptyPlistUsesFileNameAsLabel() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write([:], named: "test.empty.agent.plist", in: dir)

        let scan = LaunchAgentScanner(directory: dir).scan()
        #expect(scan.jobs.count == 1)
        #expect(scan.jobs[0].label == "test.empty.agent")
        #expect(scan.jobs[0].schedule == .manualOnly)
        #expect(scan.jobs[0].schedule.text == "직접 실행만")
    }

    @Test func labelInFileWinsOverFileName() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(["Label": "test.real.label"], named: "other-name.plist", in: dir)

        let scan = LaunchAgentScanner(directory: dir).scan()
        #expect(scan.jobs.map(\.label) == ["test.real.label"])
    }

    @Test func brokenAndNonDictionaryFilesAreReportedNotListed() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(["Label": "test.ok"], named: "test.ok.plist", in: dir)
        try Data("this is not a plist".utf8).write(to: dir.appendingPathComponent("broken.plist"))
        let arrayData = try PropertyListSerialization.data(fromPropertyList: ["a", "b"], format: .xml, options: 0)
        try arrayData.write(to: dir.appendingPathComponent("array-root.plist"))

        let scan = LaunchAgentScanner(directory: dir).scan()
        #expect(scan.jobs.map(\.label) == ["test.ok"])
        #expect(scan.unreadable.sorted() == ["array-root.plist", "broken.plist"])
    }

    @Test func ignoresOtherExtensionsAndMissingDirectory() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("x".utf8).write(to: dir.appendingPathComponent("notes.txt"))
        try Data("x".utf8).write(to: dir.appendingPathComponent(".DS_Store"))
        #expect(LaunchAgentScanner(directory: dir).scan() == LaunchAgentScan(jobs: [], unreadable: []))

        let missing = dir.appendingPathComponent("does-not-exist")
        #expect(LaunchAgentScanner(directory: missing).scan() == LaunchAgentScan(jobs: [], unreadable: []))
    }

    @Test func readsProgramAndLogPaths() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write([
            "Label": "test.paths",
            "ProgramArguments": ["/bin/echo", "hi"],
            "WorkingDirectory": "/tmp/work",
            "StandardOutPath": "/tmp/out.log",
            "StandardErrorPath": "/tmp/err.log",
        ], named: "test.paths.plist", in: dir)
        try write(["Label": "test.program", "Program": "/bin/true"], named: "test.program.plist", in: dir)

        let jobs = LaunchAgentScanner(directory: dir).scan().jobs
        let paths = try #require(jobs.first { $0.label == "test.paths" })
        #expect(paths.programArguments == ["/bin/echo", "hi"])
        #expect(paths.workingDirectory == "/tmp/work")
        #expect(paths.standardOutPath == "/tmp/out.log")
        #expect(paths.standardErrorPath == "/tmp/err.log")
        let program = try #require(jobs.first { $0.label == "test.program" })
        #expect(program.programArguments == ["/bin/true"])
        #expect(program.standardOutPath == nil)
    }

    @Test func detectsSymbolicLink() throws {
        let dir = try makeDirectory()
        let targetDir = try makeDirectory()
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: targetDir)
        }
        try write(["Label": "test.linked"], named: "real.plist", in: targetDir)
        try FileManager.default.createSymbolicLink(
            at: dir.appendingPathComponent("test.linked.plist"),
            withDestinationURL: targetDir.appendingPathComponent("real.plist"))
        try write(["Label": "test.plain"], named: "test.plain.plist", in: dir)

        let jobs = LaunchAgentScanner(directory: dir).scan().jobs
        #expect(jobs.first { $0.label == "test.linked" }?.isSymbolicLink == true)
        #expect(jobs.first { $0.label == "test.plain" }?.isSymbolicLink == false)
    }

    @Test func sortsByLabelIgnoringCase() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(["Label": "b.second"], named: "1.plist", in: dir)
        try write(["Label": "A.first"], named: "2.plist", in: dir)
        try write(["Label": "c.third"], named: "3.plist", in: dir)

        #expect(LaunchAgentScanner(directory: dir).scan().jobs.map(\.label) == ["A.first", "b.second", "c.third"])
    }
}
