// 일정 해석·글자 규칙을 검증하는 단위 테스트
import Foundation
import Testing
@testable import Launchduck

struct JobScheduleTests {
    private func schedule(_ plist: [String: Any]) -> JobSchedule { JobSchedule(plist: plist) }

    private func cal(_ hour: Int, _ minute: Int, weekday: Int? = nil) -> [String: Any] {
        var d: [String: Any] = ["Hour": hour, "Minute": minute]
        if let weekday { d["Weekday"] = weekday }
        return d
    }

    // MARK: 정해진 시각

    @Test func dailyFixedTime() {
        let s = schedule(["StartCalendarInterval": cal(7, 0)])
        #expect(s.text == "매일 오전 7:00")
        #expect(s.isEditable)
        #expect(s.kind == .fixedTime)
        #expect(s.fixedTime == FixedTime(hour: 7, minute: 0, weekdays: JobSchedule.allWeekdays))
    }

    @Test func weekdaysFixedTimeAsArray() {
        let s = schedule(["StartCalendarInterval": (1...5).map { cal(9, 0, weekday: $0) }])
        #expect(s.text == "평일 오전 9:00")
        #expect(s.isEditable)
        #expect(s.fixedTime?.weekdays == [1, 2, 3, 4, 5])
    }

    @Test func monWedFriFixedTime() {
        let s = schedule(["StartCalendarInterval": [1, 3, 5].map { cal(3, 33, weekday: $0) }])
        #expect(s.text == "월·수·금요일 오전 3:33")
        #expect(s.isEditable)
    }

    @Test func singleWeekday() {
        let s = schedule(["StartCalendarInterval": cal(18, 5, weekday: 0)])
        #expect(s.text == "일요일 오후 6:05")
    }

    @Test func sevenMeansSunday() {
        let s = schedule(["StartCalendarInterval": [cal(8, 0, weekday: 7), cal(8, 0, weekday: 6)]])
        #expect(s.fixedTime?.weekdays == [0, 6])
        #expect(s.text == "일·토요일 오전 8:00")
    }

    @Test func allSevenWeekdaysIsDaily() {
        let s = schedule(["StartCalendarInterval": (0...6).map { cal(1, 30, weekday: $0) }])
        #expect(s.text == "매일 오전 1:30")
    }

    @Test func midnightAndNoon() {
        #expect(schedule(["StartCalendarInterval": cal(0, 0)]).text == "매일 오전 12:00")
        #expect(schedule(["StartCalendarInterval": cal(12, 0)]).text == "매일 오후 12:00")
        #expect(schedule(["StartCalendarInterval": cal(12, 7)]).text == "매일 오후 12:07")
        #expect(schedule(["StartCalendarInterval": cal(23, 59)]).text == "매일 오후 11:59")
    }

    @Test func minuteIsTwoDigits() {
        #expect(schedule(["StartCalendarInterval": cal(9, 5)]).text == "매일 오전 9:05")
    }

    // MARK: 정해진 시각, 보기만

    @Test func minuteOnlyTopOfHour() {
        let s = schedule(["StartCalendarInterval": ["Minute": 0]])
        #expect(s.text == "매시 정각")
        #expect(!s.isEditable)
        #expect(s.kind == .fixedTime)
    }

    @Test func minuteOnlyQuarter() {
        let s = schedule(["StartCalendarInterval": ["Minute": 15]])
        #expect(s.text == "매시 15분")
        #expect(!s.isEditable)
    }

    @Test func dayOfMonth() {
        let s = schedule(["StartCalendarInterval": ["Day": 1, "Hour": 9, "Minute": 0]])
        #expect(s.text == "매월 1일 오전 9:00")
        #expect(!s.isEditable)
    }

    @Test func monthAndDay() {
        let s = schedule(["StartCalendarInterval": ["Month": 3, "Day": 15, "Hour": 14, "Minute": 30]])
        #expect(s.text == "매년 3월 15일 오후 2:30")
        #expect(!s.isEditable)
    }

    @Test func multipleEntriesWithDifferentTimes() {
        let s = schedule(["StartCalendarInterval": [cal(9, 0), cal(13, 30), cal(18, 0)]])
        #expect(s.text == "매일 오전 9:00 외 2개")
        #expect(!s.isEditable)
        #expect(s.fixedTime == nil)
    }

    @Test func multipleEntriesFirstTextKeepsItsWeekday() {
        let s = schedule(["StartCalendarInterval": [cal(9, 0, weekday: 1), cal(15, 0, weekday: 3)]])
        #expect(s.text == "월요일 오전 9:00 외 1개")
    }

    @Test func hourOnlyIsViewOnly() {
        let s = schedule(["StartCalendarInterval": ["Hour": 7]])
        #expect(s.text == "매일 오전 7시 매분")
        #expect(!s.isEditable)
    }

    @Test func emptyCalendarArrayFallsThrough() {
        let s = schedule(["StartCalendarInterval": [Any](), "RunAtLoad": true])
        #expect(s == .atLogin)
    }

    // MARK: 일정 간격

    @Test func intervalMinutes() {
        let s = schedule(["StartInterval": 1800])
        #expect(s.text == "30분마다")
        #expect(s.isEditable)
        #expect(s.kind == .interval)
    }

    @Test func intervalOneMinute() {
        #expect(schedule(["StartInterval": 60]).text == "1분마다")
    }

    @Test func intervalHours() {
        #expect(schedule(["StartInterval": 3600]).text == "1시간마다")
        #expect(schedule(["StartInterval": 7200]).text == "2시간마다")
    }

    @Test func intervalNotMultipleOf60IsViewOnly() {
        let s = schedule(["StartInterval": 45])
        #expect(s.text == "45초마다")
        #expect(!s.isEditable)
    }

    @Test func intervalNotMultipleOf3600ButOf60() {
        #expect(schedule(["StartInterval": 5400]).text == "90분마다")
    }

    @Test func nonPositiveIntervalIsIgnored() {
        #expect(schedule(["StartInterval": 0]) == .manualOnly)
        #expect(schedule(["StartInterval": -5]) == .manualOnly)
    }

    // MARK: 그 밖의 종류

    @Test func keepAliveTrue() {
        let s = schedule(["KeepAlive": true])
        #expect(s.text == "상시 유지")
        #expect(!s.isEditable)
        #expect(s.kind == .keepAlive)
    }

    @Test func keepAliveDictionary() {
        #expect(schedule(["KeepAlive": ["SuccessfulExit": false]]) == .keepAlive)
    }

    @Test func keepAliveFalseOrEmptyIsIgnored() {
        #expect(schedule(["KeepAlive": false]) == .manualOnly)
        #expect(schedule(["KeepAlive": [String: Any]()]) == .manualOnly)
    }

    @Test func watchPathsAndQueueDirectories() {
        let watch = schedule(["WatchPaths": ["/tmp/a"]])
        #expect(watch.text == "파일이 바뀌면")
        #expect(!watch.isEditable)
        #expect(watch.kind == .fileWatch)
        #expect(schedule(["QueueDirectories": ["/tmp/q"]]) == .fileWatch)
        #expect(schedule(["WatchPaths": [String]()]) == .manualOnly)
    }

    @Test func runAtLoadOnly() {
        let s = schedule(["RunAtLoad": true])
        #expect(s.text == "로그인 시")
        #expect(!s.isEditable)
        #expect(s.kind == .atLogin)
        #expect(schedule(["RunAtLoad": false]) == .manualOnly)
    }

    @Test func emptyPlistIsManualOnly() {
        let s = schedule([:])
        #expect(s.text == "직접 실행만")
        #expect(!s.isEditable)
        #expect(s.kind == .manualOnly)
    }

    // MARK: 키가 여럿일 때 표 위쪽이 이긴다

    @Test func calendarBeatsRunAtLoadAndKeepAlive() {
        let s = schedule(["StartCalendarInterval": cal(7, 0), "RunAtLoad": true, "KeepAlive": true])
        #expect(s.kind == .fixedTime)
    }

    @Test func intervalBeatsKeepAlive() {
        #expect(schedule(["StartInterval": 600, "KeepAlive": true]).kind == .interval)
    }

    @Test func keepAliveBeatsRunAtLoad() {
        #expect(schedule(["KeepAlive": true, "RunAtLoad": true]).kind == .keepAlive)
    }

    @Test func watchPathsBeatsRunAtLoad() {
        #expect(schedule(["WatchPaths": ["/x"], "RunAtLoad": true]).kind == .fileWatch)
    }

    // MARK: 보조 글자 함수

    @Test func weekdaysText() {
        #expect(JobSchedule.weekdaysText([]) == "매일")
        #expect(JobSchedule.weekdaysText(JobSchedule.allWeekdays) == "매일")
        #expect(JobSchedule.weekdaysText([1, 2, 3, 4, 5]) == "평일")
        #expect(JobSchedule.weekdaysText([1, 3, 5]) == "월·수·금요일")
        #expect(JobSchedule.weekdaysText([2]) == "화요일")
    }

    @Test func invalidHourMakesItViewOnly() {
        let s = schedule(["StartCalendarInterval": ["Hour": 25, "Minute": 0]])
        #expect(!s.isEditable)
    }
}
