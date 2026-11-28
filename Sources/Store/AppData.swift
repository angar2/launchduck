// 앱 데이터 파일 jobs.json(작업별 설명·프로젝트·탭)의 모양과 읽기
import Foundation

/// 작업이 드는 탭. 앱 데이터에 기록이 없거나 알 수 없는 값이면 그 외다.
enum JobTab: String, Equatable, Hashable, Sendable, CaseIterable {
    case mine
    case others
}

/// `jobs.json`의 작업 항목 하나. 없는 칸은 nil이다.
struct AppDataEntry: Equatable, Sendable {
    /// 설명 한 줄. 앞뒤 공백을 지운 뒤 비면 nil.
    var description: String?
    /// 프로젝트 이름. 앞뒤 공백을 지운 뒤 비면 nil(미분류).
    var project: String?
    /// `mine`·`others`. 없거나 알 수 없는 값이면 nil(그 외로 본다).
    var tab: JobTab?

    init(description: String? = nil, project: String? = nil, tab: JobTab? = nil) {
        self.description = Self.clean(description)
        self.project = Self.clean(project)
        self.tab = tab
    }

    private static func clean(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

/// `jobs.json` 전체. 열쇠는 Label이다.
struct AppData: Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var jobs: [String: AppDataEntry]

    static let empty = AppData(version: currentVersion, jobs: [:])

    /// 사람이나 AI가 쓴 JSON을 읽는다. 앱이 나중에 바꾼 칸만 고쳐 쓸 수 있도록,
    /// 구조가 다르면 덮어쓰지 않게 깨진 것으로 본다. 칸 하나의 값 종류만 다르면 그 칸만 버린다.
    static func decode(_ data: Data) throws -> AppData {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw AppDataError.invalidJSON(error.localizedDescription)
        }
        guard let root = object as? [String: Any] else { throw AppDataError.invalidShape("맨 위가 객체가 아니다") }
        var version = currentVersion
        if let value = root["version"] {
            guard let number = value as? NSNumber, number.intValue == currentVersion,
                  CFGetTypeID(number) != CFBooleanGetTypeID() else {
                throw AppDataError.unsupportedVersion("\(value)")
            }
            version = number.intValue
        }
        var jobs: [String: AppDataEntry] = [:]
        if let value = root["jobs"] {
            guard let dict = value as? [String: Any] else { throw AppDataError.invalidShape("jobs가 객체가 아니다") }
            for (label, item) in dict {
                guard let fields = item as? [String: Any] else { throw AppDataError.invalidShape("jobs.\(label)이 객체가 아니다") }
                jobs[label] = AppDataEntry(
                    description: fields["description"] as? String,
                    project: fields["project"] as? String,
                    tab: (fields["tab"] as? String).flatMap(JobTab.init(rawValue:)))
            }
        }
        return AppData(version: version, jobs: jobs)
    }
}

enum AppDataError: Error, Equatable {
    case unreadable(String)
    case invalidJSON(String)
    case invalidShape(String)
    case unsupportedVersion(String)
}

/// `jobs.json` 한 번 읽은 결과.
enum AppDataLoad: Equatable, Sendable {
    /// 파일이 없다. 빈 상태로 시작하고, 처음 쓸 때 폴더와 파일을 만든다.
    case missing
    case loaded(AppData)
    /// 읽을 수 없거나 JSON이 깨졌다. 읽기 전용으로 열고, 고쳐질 때까지 쓰지 않는다.
    case corrupt(String)
}

/// `jobs.json` 파일 하나. 이 타입은 읽기만 하고, 쓰기(다시 읽고 바꾼 칸만 고친 뒤
/// 임시 파일 이름 바꾸기)는 `AppDataWriter`가 맡는다.
struct AppDataFile: Equatable, Sendable {
    var url: URL

    func load() -> AppDataLoad {
        let path = url.path
        guard FileManager.default.fileExists(atPath: path) else { return .missing }
        guard let data = FileManager.default.contents(atPath: path) else {
            return .corrupt("\(AppDataError.unreadable(path))")
        }
        do {
            return .loaded(try AppData.decode(data))
        } catch {
            return .corrupt("\(error)")
        }
    }
}
