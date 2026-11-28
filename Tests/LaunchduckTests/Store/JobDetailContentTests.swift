// 상세 화면 내용(설정 파일 읽기·로그 끝부분 읽기·크기 글자)의 단위 테스트. 임시 폴더만 쓴다
import Foundation
import Testing
@testable import Launchduck

private struct Folder {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-detail-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func file(_ name: String, _ content: String) throws -> String {
        let url = root.appendingPathComponent(name)
        try Data(content.utf8).write(to: url)
        return url.path
    }

    func plist(_ name: String, _ dict: [String: Any]) throws -> URL {
        let url = root.appendingPathComponent(name)
        try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0).write(to: url)
        return url
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

struct JobDetailContentTests {
    @Test func sizeTextUsesBytesKilobytesAndMegabytes() {
        #expect(JobDetailLoader.sizeText(bytes: 0) == "0 B")
        #expect(JobDetailLoader.sizeText(bytes: 1023) == "1023 B")
        #expect(JobDetailLoader.sizeText(bytes: 182 * 1024) == "182 KB")
        #expect(JobDetailLoader.sizeText(bytes: 64 * 1024 + 300) == "64 KB")
        #expect(JobDetailLoader.sizeText(bytes: 1_572_864) == "1.5 MB")
    }

    @Test func configIsReadFromTheFileAndPrintedLikePlutil() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let url = try folder.plist("a.plist", ["Label": "a", "StartInterval": 3600])
        let text = JobDetailLoader.readConfig(at: url).map(\.text).joined()
        #expect(text == "{\n  \"Label\" => \"a\"\n  \"StartInterval\" => 3600\n}")
    }

    @Test func unreadableConfigGivesNoRuns() throws {
        let folder = try Folder()
        defer { folder.remove() }
        #expect(JobDetailLoader.readConfig(at: folder.root.appendingPathComponent("missing.plist")).isEmpty)
        let broken = try folder.file("broken.plist", "not a plist")
        #expect(JobDetailLoader.readConfig(at: URL(fileURLWithPath: broken)).isEmpty)
    }

    @Test func logIsReadWithPathSizeAndLines() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let path = try folder.file("out.log", "one\ntwo\r\nthree\n")
        let log = try #require(JobDetailLoader.readLog(standardOutPath: path, standardErrorPath: nil))
        #expect(log.path == path)
        #expect(log.sizeText == "15 B")
        #expect(log.lines == ["one", "two", "three"])
    }

    @Test func standardOutWinsAndStandardErrorIsTheFallback() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let out = try folder.file("out.log", "o\n")
        let err = try folder.file("err.log", "e\n")
        #expect(JobDetailLoader.readLog(standardOutPath: out, standardErrorPath: err)?.path == out)
        let missing = folder.root.appendingPathComponent("none.log").path
        #expect(JobDetailLoader.readLog(standardOutPath: missing, standardErrorPath: err)?.path == err)
    }

    @Test func noLogWhenPathsAreMissingEmptyOrDirectories() throws {
        let folder = try Folder()
        defer { folder.remove() }
        #expect(JobDetailLoader.readLog(standardOutPath: nil, standardErrorPath: nil) == nil)
        #expect(JobDetailLoader.readLog(standardOutPath: "", standardErrorPath: nil) == nil)
        #expect(JobDetailLoader.readLog(standardOutPath: folder.root.path, standardErrorPath: nil) == nil)
        #expect(JobDetailLoader.readLog(standardOutPath: folder.root.appendingPathComponent("x").path, standardErrorPath: nil) == nil)
    }

    @Test func emptyLogFileStillGivesACard() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let path = try folder.file("empty.log", "")
        let log = try #require(JobDetailLoader.readLog(standardOutPath: path, standardErrorPath: nil))
        #expect(log.lines.isEmpty)
        #expect(log.sizeText == "0 B")
    }

    @Test func bigLogKeepsOnlyTheTailAndDropsTheCutLine() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let line = String(repeating: "x", count: 99)
        let text = (0..<5000).map { "\($0)-\(line)" }.joined(separator: "\n") + "\n"
        let path = try folder.file("big.log", text)
        let log = try #require(JobDetailLoader.readLog(standardOutPath: path, standardErrorPath: nil))
        #expect(log.lines.count <= JobDetailLoader.logMaxLines)
        #expect(log.lines.last == "4999-\(line)")
        // 잘린 첫 줄이 남지 않아 모든 줄이 온전하다.
        #expect(log.lines.allSatisfy { $0.hasSuffix(line) })
        #expect(log.sizeText.hasSuffix("KB"))
    }

    @Test func loadCombinesConfigAndLogOfADefinition() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let logPath = try folder.file("t.log", "hello\n")
        let url = try folder.plist("t.plist", ["Label": "t", "StandardOutPath": logPath])
        let dict = try #require(NSDictionary(contentsOf: url) as? [String: Any])
        let content = JobDetailLoader.load(JobDefinition(plist: dict, fileURL: url))
        #expect(!content.config.isEmpty)
        #expect(content.log?.lines == ["hello"])
    }
}
