// 일정 수정 창 입력값(처음 값·요일 켜고 끄기·시각 읽기·저장할 일정 만들기)의 단위 테스트
import Foundation
import Testing
@testable import Launchduck

struct ScheduleDraftTests {
    private func schedule(_ plist: [String: Any]) -> JobSchedule { JobSchedule(plist: plist) }

    // MARK: 처음 값

    @Test func startsFromAFixedTimeSchedule() {
        let draft = ScheduleDraft(schedule: schedule(["StartCalendarInterval": [
            ["Hour": 15, "Minute": 5, "Weekday": 1], ["Hour": 15, "Minute": 5, "Weekday": 3],
        ]]))
        #expect(draft.kind == .fixedTime)
        #expect(draft.hourText == "15" && draft.minuteText == "05")
        #expect(draft.weekdays == [1, 3])
    }

    @Test func startsFromEveryDayDict() {
        let draft = ScheduleDraft(schedule: schedule(["StartCalendarInterval": ["Hour": 0, "Minute": 0]]))
        #expect(draft.weekdays == JobSchedule.allWeekdays)
        #expect(draft.hourText == "00")
    }

    @Test func startsFromIntervalInHoursWhenItDividesEvenly() {
        let draft = ScheduleDraft(schedule: schedule(["StartInterval": 7200]))
        #expect(draft.kind == .interval)
        #expect(draft.countText == "2" && draft.unit == .hours)
    }

    @Test func startsFromIntervalInMinutesOtherwise() {
        let draft = ScheduleDraft(schedule: schedule(["StartInterval": 1800]))
        #expect(draft.countText == "30" && draft.unit == .minutes)
    }

    @Test func intervalSourceOpensFixedTimeFieldsWithWeekdaysOn() {
        let draft = ScheduleDraft(schedule: schedule(["StartInterval": 600]))
        #expect(draft.hourText == "07" && draft.minuteText == "00")
        #expect(draft.weekdays == [1, 2, 3, 4, 5])
    }

    @Test func fixedTimeSourceKeepsIntervalDefaults() {
        let draft = ScheduleDraft(schedule: schedule(["StartCalendarInterval": ["Hour": 3, "Minute": 17]]))
        #expect(draft.countText == "1" && draft.unit == .minutes)
    }

    // MARK: 저장할 일정

    @Test func fixedTimeEdit() {
        var draft = ScheduleDraft(schedule: schedule(["StartCalendarInterval": ["Hour": 3, "Minute": 17]]))
        draft.hourText = "16"
        draft.minuteText = "30"
        draft.weekdays = [1, 3, 5]
        #expect(draft.edit == .fixedTime(FixedTime(hour: 16, minute: 30, weekdays: [1, 3, 5])))
    }

    @Test func toggleTurnsADayOnAndOff() {
        var draft = ScheduleDraft(schedule: schedule(["StartInterval": 600]))
        draft.toggle(weekday: 1)
        draft.toggle(weekday: 0)
        #expect(draft.weekdays == [0, 2, 3, 4, 5])
    }

    @Test func noWeekdayMeansNoEdit() {
        var draft = ScheduleDraft(schedule: schedule(["StartInterval": 600]))
        draft.kind = .fixedTime
        draft.weekdays = []
        #expect(draft.edit == nil)
    }

    @Test func intervalEditUsesTheUnit() {
        var draft = ScheduleDraft(schedule: schedule(["StartCalendarInterval": ["Hour": 3, "Minute": 17]]))
        draft.kind = .interval
        draft.countText = "30"
        #expect(draft.edit == .interval(seconds: 1800))
        draft.unit = .hours
        draft.countText = "2"
        #expect(draft.edit == .interval(seconds: 7200))
    }

    @Test func intervalIgnoresEmptyWeekdays() {
        var draft = ScheduleDraft(schedule: schedule(["StartInterval": 600]))
        draft.weekdays = []
        #expect(draft.edit == .interval(seconds: 600))
    }

    @Test func switchingKindsKeepsEachKindsValues() {
        var draft = ScheduleDraft(schedule: schedule(["StartInterval": 7200]))
        draft.kind = .fixedTime
        draft.hourText = "9"
        draft.kind = .interval
        #expect(draft.edit == .interval(seconds: 7200))
        draft.kind = .fixedTime
        #expect(draft.hour == 9)
    }

    // MARK: 입력 읽기

    @Test func timeIsClampedAndUnreadableFallsBackToDefault() {
        var draft = ScheduleDraft(schedule: schedule(["StartInterval": 600]))
        draft.hourText = "99"
        draft.minuteText = "-4"
        #expect(draft.hour == 23 && draft.minute == 0)
        draft.hourText = ""
        draft.minuteText = "abc"
        #expect(draft.hour == 7 && draft.minute == 0)
        draft.hourText = " 8 "
        draft.minuteText = "75"
        #expect(draft.hour == 8 && draft.minute == 59)
    }

    @Test func intervalCountIsAtLeastOneAndBounded() {
        var draft = ScheduleDraft(schedule: schedule(["StartInterval": 600]))
        draft.countText = "0"
        #expect(draft.count == 1)
        draft.countText = ""
        #expect(draft.count == 1)
        draft.countText = "-5"
        #expect(draft.count == 1)
        draft.countText = "99999999999999999999"
        #expect(draft.count == 1)
        draft.countText = "999999999"
        #expect(draft.count == ScheduleDraft.maxCount)
    }
}
