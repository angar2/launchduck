// 일정 수정 창이 들고 있는 입력값: 처음 값 정하기, 종류별 칸, 저장할 일정(ScheduleEdit) 만들기
import Foundation

/// 일정 수정 창의 입력 상태. 종류를 오가도 각 종류의 칸 값은 남는다.
struct ScheduleDraft: Equatable {
    enum Kind: Equatable, CaseIterable {
        case fixedTime, interval

        var title: String {
            switch self {
            case .fixedTime: "정해진 시각"
            case .interval: "일정 간격"
            }
        }
    }

    enum Unit: Equatable, CaseIterable {
        case minutes, hours

        var title: String {
            switch self {
            case .minutes: "분"
            case .hours: "시간"
            }
        }

        var seconds: Int {
            switch self {
            case .minutes: 60
            case .hours: 3600
            }
        }
    }

    static let weekdayNames = ["일", "월", "화", "수", "목", "금", "토"]
    /// 일정 간격에서 넘어올 때 켜진 채 시작하는 요일(월~금).
    static let defaultWeekdays: Set<Int> = [1, 2, 3, 4, 5]
    static let defaultHour = 7
    static let defaultMinute = 0
    /// 아주 큰 값을 붙여 넣어도 초 단위가 넘치지 않게 하는 간격 상한.
    static let maxCount = 100_000

    var kind: Kind
    /// 시·분은 글자 그대로 들고 있다가 저장할 때 숫자로 바꾼다. 못 읽으면 기본값, 범위 밖이면 가장 가까운 값.
    var hourText: String
    var minuteText: String
    var weekdays: Set<Int>
    var countText: String
    var unit: Unit

    /// 지금 일정에서 시작한다. 정해진 시각이면 그 값, 일정 간격이면 그 간격, 아니면 기본값(07:00, 평일, 1분)이다.
    init(schedule: JobSchedule) {
        var kind = Kind.fixedTime
        var hour = Self.defaultHour
        var minute = Self.defaultMinute
        var weekdays = Self.defaultWeekdays
        var count = 1
        var unit = Unit.minutes
        switch schedule {
        case .calendar:
            if let fixed = schedule.fixedTime {
                hour = fixed.hour
                minute = fixed.minute
                weekdays = fixed.weekdays
            }
        case .interval(let seconds):
            kind = .interval
            if seconds % Unit.hours.seconds == 0 {
                (count, unit) = (seconds / Unit.hours.seconds, .hours)
            } else {
                (count, unit) = (max(1, seconds / Unit.minutes.seconds), .minutes)
            }
        default:
            break
        }
        self.kind = kind
        self.hourText = String(format: "%02d", hour)
        self.minuteText = String(format: "%02d", minute)
        self.weekdays = weekdays
        self.countText = String(count)
        self.unit = unit
    }

    mutating func toggle(weekday: Int) {
        if weekdays.contains(weekday) {
            weekdays.remove(weekday)
        } else {
            weekdays.insert(weekday)
        }
    }

    var hour: Int { Self.clamp(hourText, default: Self.defaultHour, range: 0...23) }
    var minute: Int { Self.clamp(minuteText, default: Self.defaultMinute, range: 0...59) }
    /// 간격 숫자. 1 미만이거나 못 읽으면 1이다.
    var count: Int { Self.clamp(countText, default: 1, range: 1...Self.maxCount) }

    /// 저장할 일정. 정해진 시각인데 요일을 하나도 안 골랐으면 nil이다(알림 `요일 선택 필요`).
    var edit: ScheduleEdit? {
        switch kind {
        case .fixedTime:
            guard !weekdays.isEmpty else { return nil }
            return .fixedTime(FixedTime(hour: hour, minute: minute, weekdays: weekdays))
        case .interval:
            return .interval(seconds: count * unit.seconds)
        }
    }

    private static func clamp(_ text: String, default fallback: Int, range: ClosedRange<Int>) -> Int {
        guard let value = Int(text.trimmingCharacters(in: .whitespaces)) else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
