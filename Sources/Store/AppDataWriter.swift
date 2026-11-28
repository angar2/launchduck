// 앱 데이터 파일 jobs.json에 한 작업의 한 칸을 안전하게 쓴다
import Foundation

/// 앱이 쓰는 칸 하나와 새 값. 설명·프로젝트는 nil이나 빈 글자면 그 칸을 지운다.
enum AppDataField: Equatable, Sendable {
    case description(String?)
    case project(String?)
    case tab(JobTab)

    /// 프로젝트 이름 최대 글자 수.
    static let maxProjectLength = 20

    /// 앞뒤 공백을 지우고 글자 수 한계를 맞춘 값. 지울 칸은 nil.
    var normalized: AppDataField {
        switch self {
        case .description(let text):
            return .description(Self.trimmed(text))
        case .project(let text):
            // 프로젝트는 한 줄이다. 줄바꿈이 섞이면 공백 하나로 바꾼다.
            let oneLine = text.map { $0.components(separatedBy: .newlines).joined(separator: " ") }
            return .project(Self.trimmed(Self.trimmed(oneLine).map { String($0.prefix(Self.maxProjectLength)) }))
        case .tab:
            return self
        }
    }

    private static func trimmed(_ text: String?) -> String? {
        guard let value = text?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}

enum AppDataWriteError: Error, Equatable {
    /// 파일이 깨져 있어 쓰지 않았다. 파일은 그대로다.
    case corrupt(String)
    case failed(String)
}

/// `jobs.json` 쓰기. 쓸 때마다 파일을 다시 읽고, 해당 Label의 해당 칸만 바꾼 뒤, 임시 파일에 써서 이름을 바꾼다.
/// 다른 Label 항목·같은 항목의 다른 칸·알 수 없는 칸은 건드리지 않고, 사라진 작업의 항목도 지우지 않는다.
struct AppDataWriter: Equatable, Sendable {
    var url: URL

    /// 같은 앱 안의 저장이 읽고 고쳐 쓰는 사이에 끼어 칸을 잃지 않도록 한 번에 하나씩 쓴다.
    private static let lock = NSLock()

    /// 한 칸을 쓰고, 쓴 뒤 파일 내용을 앱 데이터로 돌려준다.
    /// `fillingProject`가 있으면 같은 쓰기 안에서, 파일에 그 작업의 프로젝트가 비어 있을 때만 그 값을 프로젝트로 채운다(이미 값이 있으면 덮어쓰지 않는다).
    /// 파일이 깨져 있으면 `corrupt`로 던지고 파일을 건드리지 않는다.
    @discardableResult
    func apply(_ field: AppDataField, to label: String, fillingProject: String? = nil) throws -> AppData {
        Self.lock.lock()
        defer { Self.lock.unlock() }

        var root = try readRoot()
        var jobs = root["jobs"] as? [String: Any] ?? [:]
        var entry = jobs[label] as? [String: Any] ?? [:]
        // 설명·프로젝트가 nil이면 그 칸을 지운다.
        switch field.normalized {
        case .description(let text): entry["description"] = text
        case .project(let text): entry["project"] = text
        case .tab(let tab): entry["tab"] = tab.rawValue
        }
        if case .project(let name?) = AppDataField.project(fillingProject).normalized {
            let current = (entry["project"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if current.isEmpty { entry["project"] = name }
        }
        jobs[label] = entry
        root["jobs"] = jobs
        root["version"] = AppData.currentVersion

        let data: Data
        do {
            data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        } catch {
            throw AppDataWriteError.failed("jobs.json 생성 실패")
        }
        try replaceFile(with: data)
        return try AppData.decode(data)
    }

    /// 파일을 읽어 맨 위 객체를 돌려준다. 없으면 빈 객체. 깨졌으면 던진다.
    private func readRoot() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        guard let data = FileManager.default.contents(atPath: url.path) else {
            throw AppDataWriteError.corrupt("\(AppDataError.unreadable(url.path))")
        }
        do {
            _ = try AppData.decode(data)
        } catch {
            throw AppDataWriteError.corrupt("\(error)")
        }
        // decode를 통과했으므로 맨 위는 객체다.
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw AppDataWriteError.corrupt("맨 위가 객체가 아니다")
        }
        return root
    }

    /// 같은 폴더의 임시 파일에 쓰고 이름을 바꿔 덮는다. 쓰는 도중 끊겨도 원본이 반쯤 써진 채 남지 않는다.
    private func replaceFile(with data: Data) throws {
        let directory = url.deletingLastPathComponent()
        let temporary = directory.appendingPathComponent(".jobs.json.\(UUID().uuidString).tmp")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: temporary)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw AppDataWriteError.failed("jobs.json 쓰기 실패")
        }
        if rename(temporary.path, url.path) != 0 {
            try? FileManager.default.removeItem(at: temporary)
            throw AppDataWriteError.failed("jobs.json 쓰기 실패")
        }
    }
}
