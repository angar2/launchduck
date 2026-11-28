// 상세 화면이 보여 줄 설정 파일 내용과 로그 끝부분을 파일에서 읽는 계산
import Foundation

/// 로그 카드가 그릴 내용. 로그 파일이 있을 때만 만든다.
struct LogContent: Equatable, Sendable {
    var path: String
    /// 머리에 붙는 크기 글자(예: `182 KB`).
    var sizeText: String
    /// 파일 끝의 마지막 줄들(오래된 줄부터).
    var lines: [String]
}

/// 한 작업의 상세 내용. 설정 카드와 로그 카드가 읽는다.
struct JobDetailContent: Equatable, Sendable {
    /// 설정 파일 내용을 `plutil -p` 모양으로 만든 글자 조각. 파일을 읽지 못하면 빈 목록.
    var config: [PlistRun]
    /// 로그 경로가 없거나 파일이 없으면 nil(카드를 그리지 않는다).
    var log: LogContent?

    static let empty = JobDetailContent(config: [], log: nil)
}

enum JobDetailLoader {
    /// 로그는 파일 끝 이만큼만 읽는다.
    static let logTailBytes = 128 * 1024
    /// 그리는 줄은 마지막 이만큼만이다.
    static let logMaxLines = 2000

    /// 설정 파일과 로그를 읽는다. 설정은 언제나 파일에서 읽는다.
    static func load(_ definition: JobDefinition) -> JobDetailContent {
        JobDetailContent(
            config: readConfig(at: definition.fileURL),
            log: readLog(standardOutPath: definition.standardOutPath, standardErrorPath: definition.standardErrorPath))
    }

    /// 화면 스레드 밖에서 읽는다.
    @concurrent
    static func loadInBackground(_ definition: JobDefinition) async -> JobDetailContent {
        load(definition)
    }

    static func readConfig(at url: URL) -> [PlistRun] {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        else { return [] }
        return PlistPrinter.runs(of: plist)
    }

    /// `StandardOutPath` 파일을 먼저, 없으면 `StandardErrorPath` 파일을 쓴다. 둘 다 없으면 nil.
    static func readLog(standardOutPath: String?, standardErrorPath: String?) -> LogContent? {
        for path in [standardOutPath, standardErrorPath] {
            guard let path, !path.isEmpty, let content = readLog(at: path) else { continue }
            return content
        }
        return nil
    }

    private static func readLog(at path: String) -> LogContent? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue,
              let handle = FileHandle(forReadingAtPath: path)
        else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        let start = size > UInt64(logTailBytes) ? size - UInt64(logTailBytes) : 0
        guard (try? handle.seek(toOffset: start)) != nil else { return nil }
        let data = (try? handle.readToEnd()) ?? Data()
        let lines = tailLines(of: data, cutAtStart: start > 0)
        return LogContent(path: path, sizeText: sizeText(bytes: Int(size)), lines: lines)
    }

    /// 읽은 끝부분을 줄로 나눈다. 앞이 잘렸으면 반쯤 잘린 첫 줄은 버린다. 마지막 `logMaxLines`줄만 남긴다.
    static func tailLines(of data: Data, cutAtStart: Bool) -> [String] {
        // Swift는 "\r\n"을 글자 하나로 세므로 둘 다 줄 끝으로 따로 적는다.
        var lines = String(decoding: data, as: UTF8.self)
            .split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }
            .map(String.init)
        if cutAtStart, !lines.isEmpty { lines.removeFirst() }
        if lines.last == "" { lines.removeLast() }
        return Array(lines.suffix(logMaxLines))
    }

    /// 1024 단위 크기 글자. 1 MB 미만은 정수(`182 KB`), 그 이상은 소수 한 자리(`1.5 MB`).
    static func sizeText(bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kilobytes = Double(bytes) / 1024
        if kilobytes < 1024 { return "\(Int(kilobytes.rounded())) KB" }
        let megabytes = kilobytes / 1024
        if megabytes < 1024 { return String(format: "%.1f MB", megabytes) }
        return String(format: "%.1f GB", megabytes / 1024)
    }
}
