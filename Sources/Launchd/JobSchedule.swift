// 설정 파일의 일정 키를 해석해 일정 종류·화면 글자·수정 가능 여부를 내는 값 타입
import Foundation

/// 설정 파일의 `StartCalendarInterval` 항목 하나. 값이 없는 칸은 nil이다.
struct CalendarEntry: Equatable, Sendable {
    var minute: Int?
    var hour: Int?
    var day: Int?
    var month: Int?
    /// 0 = 일 ... 6 = 토. launchd는 7도 일요일로 읽으므로 만들 때 0으로 바꾼다.
    var weekday: Int?

    init(minute: Int? = nil, hour: Int? = nil, day: Int? = nil, month: Int? = nil, weekday: Int? = nil) {
        self.minute = minute
        self.hour = hour
        self.day = day
        self.month = month
        self.weekday = weekday.map { $0 == 7 ? 0 : $0 }
    }

    init(plist dict: [String: Any]) {
        func int(_ key: String) -> Int? {
            if let n = dict[key] as? Int { return n }
            if let n = dict[key] as? NSNumber { return n.intValue }
            return nil
        }
        self.init(minute: int("Minute"), hour: int("Hour"), day: int("Day"), month: int("Month"), weekday: int("Weekday"))
    }
}

/// 앱이 일정 수정 창에서 고칠 수 있는 "정해진 시각": 시·분과 요일 묶음.
struct FixedTime: Equatable, Sendable {
    var hour: Int
    var minute: Int
    /// 도는 요일들(0 = 일 ... 6 = 토). 7일 모두면 "매일"이다.
    var weekdays: Set<Int>
}

/// 설정 파일이 말하는 일정(작업이 언제 도는가).
enum JobSchedule: Equatable, Sendable {
    /// `StartCalendarInterval`: 항목 하나 이상.
    case calendar([CalendarEntry])
    /// `StartInterval`: 초 단위 간격(1 이상).
    case interval(seconds: Int)
    /// `KeepAlive`
    case keepAlive
    /// `WatchPaths` 또는 `QueueDirectories`
    case fileWatch
    /// `RunAtLoad`만
    case atLogin
    /// 실행 조건 없음(빈 설정 파일 포함)
    case manualOnly

    enum Kind: Equatable, Sendable {
        case fixedTime, interval, keepAlive, fileWatch, atLogin, manualOnly
    }

    /// 목록 카드가 "정해진 시각과 일정 간격 작업에만" 작은 글자를 붙이는 데 쓰는 큰 분류.
    /// 정해진 시각 = `StartCalendarInterval`(표에서 보기만인 모양 포함).
    var kind: Kind {
        switch self {
        case .calendar: .fixedTime
        case .interval: .interval
        case .keepAlive: .keepAlive
        case .fileWatch: .fileWatch
        case .atLogin: .atLogin
        case .manualOnly: .manualOnly
        }
    }

    // MARK: 설정 파일에서 해석

    /// 설정 파일 사전에서 일정을 해석한다. 일정 키가 여럿이면 7절 표의 위쪽이 이긴다.
    init(plist dict: [String: Any]) {
        if let entries = Self.calendarEntries(dict["StartCalendarInterval"]), !entries.isEmpty {
            self = .calendar(entries)
        } else if let seconds = Self.intValue(dict["StartInterval"]), seconds > 0 {
            self = .interval(seconds: seconds)
        } else if Self.isKeepAlive(dict["KeepAlive"]) {
            self = .keepAlive
        } else if Self.isNonEmptyArray(dict["WatchPaths"]) || Self.isNonEmptyArray(dict["QueueDirectories"]) {
            self = .fileWatch
        } else if Self.isTrue(dict["RunAtLoad"]) {
            self = .atLogin
        } else {
            self = .manualOnly
        }
    }

    private static func calendarEntries(_ value: Any?) -> [CalendarEntry]? {
        if let dict = value as? [String: Any] { return [CalendarEntry(plist: dict)] }
        if let array = value as? [Any] {
            return array.compactMap { ($0 as? [String: Any]).map(CalendarEntry.init(plist:)) }
        }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let n = value as? Int { return n }
        if let n = value as? NSNumber { return n.intValue }
        return nil
    }

    private static func isTrue(_ value: Any?) -> Bool {
        (value as? Bool) == true
    }

    /// `KeepAlive`는 true이거나, 조건을 담은 사전(빈 사전은 조건 없음 = 꺼짐으로 본다)이다.
    private static func isKeepAlive(_ value: Any?) -> Bool {
        if let flag = value as? Bool { return flag }
        if let dict = value as? [String: Any] { return !dict.isEmpty }
        return false
    }

    private static func isNonEmptyArray(_ value: Any?) -> Bool {
        guard let array = value as? [Any] else { return false }
        return !array.isEmpty
    }

    // MARK: 수정 가능 여부

    /// 일정 수정 창이 고칠 수 있는 "정해진 시각"이면 그 값. 항목이 모두 같은 시·분이고
    /// 일·월이 없으면 요일만 달라도 하나로 묶는다(앱이 저장하는 모양과 같다).
    var fixedTime: FixedTime? {
        guard case .calendar(let entries) = self, let first = entries.first,
              let hour = first.hour, let minute = first.minute else { return nil }
        var weekdays = Set<Int>()
        for entry in entries {
            guard entry.hour == hour, entry.minute == minute, entry.day == nil, entry.month == nil else { return nil }
            if let weekday = entry.weekday {
                guard (0...6).contains(weekday) else { return nil }
                weekdays.insert(weekday)
            } else {
                weekdays = Self.allWeekdays
            }
        }
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return FixedTime(hour: hour, minute: minute, weekdays: weekdays)
    }

    /// 일정 수정 창으로 고칠 수 있는가: 정해진 시각(시·분 있음) 또는 60초의 배수 간격.
    var isEditable: Bool {
        switch self {
        case .calendar: fixedTime != nil
        case .interval(let seconds): seconds % 60 == 0
        default: false
        }
    }

    // MARK: 화면 글자

    /// 화면에 보이는 일정 글자. 예: `매일 오전 7:00`, `30분마다`, `상시 유지`.
    var text: String {
        switch self {
        case .calendar(let entries):
            if let fixed = fixedTime { return Self.text(of: fixed) }
            guard let first = entries.first else { return "직접 실행만" }
            let head = Self.text(of: first)
            return entries.count > 1 ? "\(head) 외 \(entries.count - 1)개" : head
        case .interval(let seconds):
            return Self.intervalText(seconds)
        case .keepAlive:
            return "상시 유지"
        case .fileWatch:
            return "파일이 바뀌면"
        case .atLogin:
            return "로그인 시"
        case .manualOnly:
            return "직접 실행만"
        }
    }

    static let allWeekdays: Set<Int> = Set(0...6)
    private static let weekdayNames = ["일", "월", "화", "수", "목", "금", "토"]

    /// 요일 글자: 7일 모두면 "매일", 월~금이면 "평일", 그 밖은 `월·수·금요일`.
    static func weekdaysText(_ weekdays: Set<Int>) -> String {
        let valid = weekdays.filter { (0...6).contains($0) }
        if valid.isEmpty || valid.count == 7 { return "매일" }
        if valid == [1, 2, 3, 4, 5] { return "평일" }
        let names = valid.sorted().map { weekdayNames[$0] }
        return names.joined(separator: "·") + "요일"
    }

    /// 시각 글자: 12시간제. 0시는 `오전 12:00`, 12시는 `오후 12:00`.
    static func timeText(hour: Int, minute: Int) -> String {
        let period = hour < 12 ? "오전" : "오후"
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return "\(period) \(h12):" + String(format: "%02d", minute)
    }

    /// 간격 글자: 3600초의 배수면 "N시간마다", 60초의 배수면 "N분마다", 아니면 "N초마다".
    static func intervalText(_ seconds: Int) -> String {
        if seconds % 3600 == 0 { return "\(seconds / 3600)시간마다" }
        if seconds % 60 == 0 { return "\(seconds / 60)분마다" }
        return "\(seconds)초마다"
    }

    private static func text(of fixed: FixedTime) -> String {
        weekdaysText(fixed.weekdays) + " " + timeText(hour: fixed.hour, minute: fixed.minute)
    }

    /// 항목 하나의 글자. 표에 없는 모양은 보기 전용이므로 있는 칸만 정직하게 쓴다.
    private static func text(of entry: CalendarEntry) -> String {
        let timePart: String? = {
            switch (entry.hour, entry.minute) {
            case let (hour?, minute?): return timeText(hour: hour, minute: minute)
            case let (hour?, nil): return timeText(hour: hour, minute: 0).replacingOccurrences(of: ":00", with: "시") + " 매분"
            case let (nil, minute?): return minute == 0 ? "매시 정각" : "매시 \(minute)분"
            case (nil, nil): return nil
            }
        }()
        // 일·월이 있으면 요일은 launchd에서 따로 맞는 조건이라 날짜 쪽 글자만 쓴다.
        if let day = entry.day {
            let date = entry.month.map { "매년 \($0)월 \(day)일" } ?? "매월 \(day)일"
            return [date, timePart].compactMap { $0 }.joined(separator: " ")
        }
        if let month = entry.month {
            return ["\(month)월 매일", timePart].compactMap { $0 }.joined(separator: " ")
        }
        let weekdayPart = entry.weekday.map { weekdaysText([$0]) }
        switch (weekdayPart, timePart) {
        case let (weekday?, time?): return weekday + " " + time
        case let (nil, time?):
            // 분만 있는 일정("매시 15분")에는 "매일"을 붙이지 않는다.
            return entry.hour == nil ? time : "매일 " + time
        case let (weekday?, nil): return weekday + " 매분"
        case (nil, nil): return "매분"
        }
    }
}
