// 설정 파일(plist)의 일정 키만 고쳐 쓰는 곳: 링크 막기, 처음 한 번 백업, 임시 파일에 쓰고 이름 바꾸기
import Foundation

/// 일정 수정 창이 저장하려는 새 일정. 앱이 고칠 수 있는 두 종류뿐이다.
enum ScheduleEdit: Equatable, Sendable {
    /// 정해진 시각: 시·분과 요일 묶음(0 = 일 ... 6 = 토). 7일 모두면 요일 칸을 쓰지 않는다.
    case fixedTime(FixedTime)
    /// 일정 간격: 초 단위(1 이상).
    case interval(seconds: Int)
}

enum ScheduleWriteError: Error, Equatable {
    /// 설정 파일이 심볼릭 링크라 막았다. 링크 대상은 다른 프로그램이 관리하는 파일일 수 있다.
    case symbolicLink
    /// 설정 파일을 읽지 못했거나 맨 위가 사전이 아니다.
    case unreadable(String)
    /// 값이 맞지 않아 쓰지 않았다(요일 없음, 범위 밖 시각, 0 이하 간격).
    case invalid(String)
    /// 백업·임시 파일·이름 바꾸기 중 실패했다. 원본은 그대로다.
    case failed(String)

    /// 알림에 띄울 문장.
    var toastText: String {
        switch self {
        case .symbolicLink: "설정 파일이 바로 가기라서 일정을 고치지 않았어요"
        case .unreadable: "설정 파일 읽기 실패"
        case .invalid(let reason): reason
        case .failed(let reason): reason
        }
    }
}

/// 설정 파일 하나의 일정 키(`StartCalendarInterval`·`StartInterval`)만 바꿔 다시 쓴다. 다른 키는 그대로 둔다.
struct ScheduleWriter: Sendable {
    static let calendarKey = "StartCalendarInterval"
    static let intervalKey = "StartInterval"

    /// 처음 고치기 전 원본을 복사해 두는 폴더(`AppPaths.backupsDirectory`).
    var backupsDirectory: URL

    /// 새 일정을 파일에 쓴다. `label`은 백업 파일 이름(`<Label>.plist`)에 쓴다.
    func apply(_ edit: ScheduleEdit, to fileURL: URL, label: String) throws {
        let fileManager = FileManager.default
        try validate(edit)
        // 1. 심볼릭 링크면 막는다(링크 자체를 본다).
        if (try? fileManager.destinationOfSymbolicLink(atPath: fileURL.path)) != nil {
            throw ScheduleWriteError.symbolicLink
        }
        guard let original = fileManager.contents(atPath: fileURL.path) else {
            throw ScheduleWriteError.unreadable(fileURL.path)
        }
        var dict: [String: Any]
        do {
            let object = try PropertyListSerialization.propertyList(from: original, format: nil)
            guard let parsed = object as? [String: Any] else { throw ScheduleWriteError.unreadable("맨 위가 사전이 아니다") }
            dict = parsed
        } catch let error as ScheduleWriteError {
            throw error
        } catch {
            throw ScheduleWriteError.unreadable("\(error)")
        }

        // 2. 처음 고치기 전에 원본을 한 번만 복사해 둔다.
        try backUpOnce(original, label: label)

        // 3·4. 일정 키만 바꾸고 다른 종류의 키는 지운다.
        switch edit {
        case .fixedTime(let fixed):
            dict[Self.calendarKey] = Self.calendarValue(of: fixed)
            dict[Self.intervalKey] = nil
        case .interval(let seconds):
            dict[Self.intervalKey] = seconds
            dict[Self.calendarKey] = nil
        }

        // 5. XML로 같은 폴더 임시 파일에 쓰고 이름을 바꿔 덮는다.
        let data: Data
        do {
            data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        } catch {
            throw ScheduleWriteError.failed("설정 파일 생성 실패")
        }
        try replaceFile(at: fileURL, with: data)
    }

    // MARK: 값 만들기

    /// 정해진 시각을 설정 파일 값으로: 7일 모두면 사전 하나, 아니면 요일마다 사전 하나인 배열.
    static func calendarValue(of fixed: FixedTime) -> Any {
        if fixed.weekdays.count == 7 {
            return ["Hour": fixed.hour, "Minute": fixed.minute]
        }
        return fixed.weekdays.sorted().map { ["Hour": fixed.hour, "Minute": fixed.minute, "Weekday": $0] }
    }

    private func validate(_ edit: ScheduleEdit) throws {
        switch edit {
        case .fixedTime(let fixed):
            guard !fixed.weekdays.isEmpty, fixed.weekdays.allSatisfy({ (0...6).contains($0) }) else {
                throw ScheduleWriteError.invalid(ToastMessage.pickWeekdays)
            }
            guard (0...23).contains(fixed.hour), (0...59).contains(fixed.minute) else {
                throw ScheduleWriteError.invalid("시각이 올바르지 않아요")
            }
        case .interval(let seconds):
            guard seconds >= 1 else { throw ScheduleWriteError.invalid("간격은 1 이상이어야 해요") }
        }
    }

    // MARK: 파일 쓰기

    private func backUpOnce(_ original: Data, label: String) throws {
        // Label이 폴더 밖을 가리키지 못하게 한다.
        guard !label.isEmpty, !label.contains("/") else { throw ScheduleWriteError.failed("백업 이름이 올바르지 않아요") }
        let fileManager = FileManager.default
        let backup = backupsDirectory.appendingPathComponent("\(label).plist")
        if fileManager.fileExists(atPath: backup.path) { return }
        do {
            try fileManager.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
            try original.write(to: backup, options: .withoutOverwriting)
        } catch {
            throw ScheduleWriteError.failed("원본을 백업하지 못해서 일정을 고치지 않았어요")
        }
    }

    /// 같은 폴더의 임시 파일에 쓰고 이름을 바꿔 덮는다. 임시 파일 이름은 `.plist`로 끝나지 않아 폴더 읽기가 작업으로 오인하지 않는다.
    private func replaceFile(at url: URL, with data: Data) throws {
        let fileManager = FileManager.default
        let temporary = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        do {
            try data.write(to: temporary, options: .withoutOverwriting)
            // 원본의 권한을 그대로 이어받는다.
            if let permissions = (try? fileManager.attributesOfItem(atPath: url.path))?[.posixPermissions] {
                try fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: temporary.path)
            }
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw ScheduleWriteError.failed("설정 파일 쓰기 실패")
        }
        if rename(temporary.path, url.path) != 0 {
            try? fileManager.removeItem(at: temporary)
            throw ScheduleWriteError.failed("설정 파일 쓰기 실패")
        }
    }
}
