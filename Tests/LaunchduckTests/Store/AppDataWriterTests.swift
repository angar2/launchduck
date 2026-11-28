// jobs.json 쓰기(다시 읽기·한 칸만 바꾸기·임시 파일 이름 바꾸기·깨진 파일 거부)의 단위 테스트. 임시 폴더만 쓴다
import Foundation
import Testing
@testable import Launchduck

private struct WriterBox {
    let root: URL
    var directory: URL { root.appendingPathComponent("data", isDirectory: true) }
    var file: URL { directory.appendingPathComponent("jobs.json") }
    var writer: AppDataWriter { AppDataWriter(url: file) }

    init() {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-writer-\(UUID().uuidString)", isDirectory: true)
    }

    func prepare(_ json: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: file)
    }

    func raw() throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
        return try #require(object as? [String: Any])
    }

    func entry(_ label: String) throws -> [String: Any]? {
        (try raw()["jobs"] as? [String: Any])?[label] as? [String: Any]
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

struct AppDataWriterTests {
    @Test func createsFolderAndFileWhenMissing() throws {
        let box = WriterBox()
        defer { box.cleanUp() }
        let written = try box.writer.apply(.description("매일 정리"), to: "a.job")
        #expect(written.jobs["a.job"]?.description == "매일 정리")
        #expect(try box.raw()["version"] as? Int == 1)
        #expect(try box.entry("a.job")?["description"] as? String == "매일 정리")
    }

    @Test func changesOnlyTheTargetFieldAndKeepsEverythingElse() throws {
        let box = WriterBox()
        defer { box.cleanUp() }
        try box.prepare("""
        {"version": 1, "extra": {"keep": true}, "jobs": {
          "a.job": {"description": "옛 설명", "project": "Sample", "tab": "mine", "note": 7},
          "b.job": {"description": "다른 작업", "project": "alpha", "tab": "mine"},
          "gone.job": {"description": "사라진 작업", "tab": "mine"}
        }}
        """)
        try box.writer.apply(.description("새 설명"), to: "a.job")

        let a = try #require(try box.entry("a.job"))
        #expect(a["description"] as? String == "새 설명")
        #expect(a["project"] as? String == "Sample")
        #expect(a["tab"] as? String == "mine")
        #expect(a["note"] as? Int == 7)
        let b = try #require(try box.entry("b.job"))
        #expect(b["description"] as? String == "다른 작업")
        #expect(b["project"] as? String == "alpha")
        #expect(try box.entry("gone.job")?["description"] as? String == "사라진 작업")
        #expect((try box.raw()["extra"] as? [String: Any])?["keep"] as? Bool == true)
    }

    @Test func rereadsTheFileRightBeforeWriting() throws {
        let box = WriterBox()
        defer { box.cleanUp() }
        try box.prepare(#"{"version": 1, "jobs": {"a.job": {"tab": "mine"}}}"#)
        // 앱이 마지막으로 읽은 뒤 AI 세션이 다른 작업을 적어 넣었다.
        try Data(#"{"version": 1, "jobs": {"a.job": {"tab": "mine"}, "ai.new": {"description": "AI가 적음", "tab": "mine"}}}"#.utf8)
            .write(to: box.file)
        try box.writer.apply(.project("Sample"), to: "a.job")
        #expect(try box.entry("ai.new")?["description"] as? String == "AI가 적음")
        #expect(try box.entry("a.job")?["project"] as? String == "Sample")
    }

    @Test func emptyValueRemovesTheFieldButKeepsTheEntry() throws {
        let box = WriterBox()
        defer { box.cleanUp() }
        try box.prepare(#"{"version": 1, "jobs": {"a.job": {"description": "x", "project": "Sample", "tab": "mine"}}}"#)
        try box.writer.apply(.project("   "), to: "a.job")
        try box.writer.apply(.description(nil), to: "a.job")
        let entry = try #require(try box.entry("a.job"))
        #expect(entry["project"] == nil)
        #expect(entry["description"] == nil)
        #expect(entry["tab"] as? String == "mine")
    }

    @Test func trimsAndLimitsProjectToTwentyCharacters() throws {
        let box = WriterBox()
        defer { box.cleanUp() }
        let long = "가나다라마바사아자차카타파하abcdefghij"  // 24자
        let written = try box.writer.apply(.project("  \(long)  "), to: "a.job")
        #expect(written.jobs["a.job"]?.project == String(long.prefix(20)))
        try box.writer.apply(.description("  첫 줄\n둘째 줄  \n"), to: "a.job")
        #expect(try box.entry("a.job")?["description"] as? String == "첫 줄\n둘째 줄")
        try box.writer.apply(.project("a\nb"), to: "c.job")
        #expect(try box.entry("c.job")?["project"] as? String == "a b")
    }

    @Test func writesTabField() throws {
        let box = WriterBox()
        defer { box.cleanUp() }
        try box.writer.apply(.tab(.mine), to: "a.job")
        #expect(try box.entry("a.job")?["tab"] as? String == "mine")
        try box.writer.apply(.tab(.others), to: "a.job")
        #expect(try box.entry("a.job")?["tab"] as? String == "others")
    }

    @Test func refusesCorruptFilesAndLeavesThemUntouched() throws {
        let broken = [
            "{ not json",
            "[]",
            #"{"version": 2, "jobs": {}}"#,
            #"{"version": 1, "jobs": []}"#,
            #"{"version": 1, "jobs": {"a.job": "text"}}"#,
        ]
        for text in broken {
            let box = WriterBox()
            defer { box.cleanUp() }
            try box.prepare(text)
            #expect(throws: AppDataWriteError.self) { try box.writer.apply(.description("x"), to: "a.job") }
            #expect(try String(contentsOf: box.file, encoding: .utf8) == text)
        }
    }

    @Test func leavesNoTemporaryFileAndWritesReadableJSON() throws {
        let box = WriterBox()
        defer { box.cleanUp() }
        try box.writer.apply(.description("한글 설명 / 경로"), to: "a.job")
        try box.writer.apply(.project("Sample"), to: "a.job")
        let names = try FileManager.default.contentsOfDirectory(atPath: box.directory.path)
        #expect(names == ["jobs.json"])
        let text = try String(contentsOf: box.file, encoding: .utf8)
        #expect(text.contains("한글 설명 / 경로"))
        #expect(text.contains("\n"))  // 사람이 읽는 줄바꿈 모양
        #expect(try AppData.decode(Data(text.utf8)).jobs["a.job"]?.project == "Sample")
    }

    @Test func concurrentWritesDoNotLoseFields() throws {
        let box = WriterBox()
        defer { box.cleanUp() }
        let writer = box.writer
        DispatchQueue.concurrentPerform(iterations: 30) { index in
            _ = try? writer.apply(.description("설명 \(index)"), to: "job.\(index)")
        }
        let jobs = try #require(try box.raw()["jobs"] as? [String: Any])
        #expect(jobs.count == 30)
    }
}
