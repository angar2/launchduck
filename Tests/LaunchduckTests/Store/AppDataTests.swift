// jobs.json 읽기(없음·읽음·깨짐, 칸 정리)의 단위 테스트. 임시 폴더만 쓴다
import Foundation
import Testing
@testable import Launchduck

struct AppDataTests {
    private func makeFile(_ text: String?) throws -> (AppDataFile, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-appdata-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("jobs.json")
        if let text { try Data(text.utf8).write(to: url) }
        return (AppDataFile(url: url), dir)
    }

    @Test func missingFileIsMissing() throws {
        let (file, dir) = try makeFile(nil)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(file.load() == .missing)
    }

    @Test func readsSpecExample() throws {
        let (file, dir) = try makeFile("""
        {
          "version": 1,
          "jobs": {
            "test.ingest": { "description": "매일 정리", "project": "Sample", "tab": "mine" },
            "com.example.updater": { "tab": "others" }
          }
        }
        """)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(file.load() == .loaded(AppData(version: 1, jobs: [
            "test.ingest": AppDataEntry(description: "매일 정리", project: "Sample", tab: .mine),
            "com.example.updater": AppDataEntry(tab: .others),
        ])))
    }

    @Test func trimsAndDropsEmptyOrWrongTypedFields() throws {
        let data = Data("""
        {"jobs": {
          "a": {"description": "  설명  ", "project": "   ", "tab": "mine"},
          "b": {"description": 3, "project": ["x"], "tab": "sideways"},
          "c": {}
        }}
        """.utf8)
        let appData = try AppData.decode(data)
        #expect(appData.version == 1)
        #expect(appData.jobs["a"] == AppDataEntry(description: "설명", project: nil, tab: .mine))
        #expect(appData.jobs["b"] == AppDataEntry())
        #expect(appData.jobs["c"] == AppDataEntry())
    }

    @Test func emptyObjectIsEmptyData() throws {
        #expect(try AppData.decode(Data("{}".utf8)) == .empty)
    }

    @Test(arguments: [
        "{ \"version\": 1, \"jobs\": { ",
        "",
        "[]",
        "{\"jobs\": []}",
        "{\"jobs\": {\"a\": \"mine\"}}",
        "{\"version\": 2, \"jobs\": {}}",
        "{\"version\": \"1\"}",
        "{\"version\": true}",
    ])
    func brokenFilesAreCorrupt(text: String) throws {
        let (file, dir) = try makeFile(text)
        defer { try? FileManager.default.removeItem(at: dir) }
        guard case .corrupt = file.load() else {
            Issue.record("깨진 파일로 보지 않았다: \(text)")
            return
        }
    }
}
