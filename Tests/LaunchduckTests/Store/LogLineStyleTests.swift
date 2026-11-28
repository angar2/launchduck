// 로그 줄 색 판정(오류·경고·완료·보통, 줄 앞 시각)의 단위 테스트
import Testing
@testable import Launchduck

struct LogLineStyleTests {
    @Test(arguments: [
        "오류: 원본 사이트 응답 503",
        "2026-11-25 09:19:04 ERROR timeout while fetching metrics",
        "TimeoutError: read timed out",
        "Traceback (most recent call last):",
        "fatal: not a git repository",
        "[collect] 재시도 3회 모두 실패",
        "종료 코드 1",
        "process exited with exit code 127",
        "Build failed",
    ])
    func errorLines(line: String) {
        #expect(LogLineStyle.of(line).kind == .error)
    }

    @Test(arguments: ["경고: 첫 시도 응답 지연 (8s)", "2026-11-25 09:19:03 WARNING rate limit", "warn: disk almost full", "DeprecationWarning: deprecated api"])
    func warningLines(line: String) {
        #expect(LogLineStyle.of(line).kind == .warning)
    }

    @Test(arguments: ["[collect] 완료 (1.8s)", "세션 종료 (11분 42초)", "완료 (종료 코드 0)", "Done in 2.1s", "upload succeeded", "작업 성공"])
    func successLines(line: String) {
        #expect(LogLineStyle.of(line).kind == .success)
    }

    @Test(arguments: ["[collect] 계정 3개 조회", "pane 열기: /Users/example/projects/sample", "terror movies", "errand list", ""])
    func plainLines(line: String) {
        #expect(LogLineStyle.of(line).kind == .plain)
    }

    @Test func errorWinsOverWarningAndSuccess() {
        #expect(LogLineStyle.of("경고 뒤 오류로 끝남").kind == .error)
        #expect(LogLineStyle.of("완료했지만 warning 1건").kind == .warning)
        #expect(LogLineStyle.of("세션 종료 (종료 코드 2)").kind == .error)
    }

    @Test func leadingTimestampIsSplitOff() {
        let style = LogLineStyle.of("2026-11-25 09:19:04 ERROR timeout")
        #expect(style.timestamp == "2026-11-25 09:19:04 ")
        #expect(style.body == "ERROR timeout")

        #expect(LogLineStyle.of("[2026-11-25T09:19:05+09:00] 재시도 1회").timestamp == "[2026-11-25T09:19:05+09:00] ")
        #expect(LogLineStyle.of("07:12:40 gateway 시작").timestamp == "07:12:40 ")
        #expect(LogLineStyle.of("2026-11-25 09:19:02.123Z done").timestamp == "2026-11-25 09:19:02.123Z ")
    }

    @Test func timestampOnlyLineIsAllTimestamp() {
        let style = LogLineStyle.of("2026-11-26 07:00:01")
        #expect(style.timestamp == "2026-11-26 07:00:01")
        #expect(style.body.isEmpty)
        #expect(style.kind == .plain)
    }

    @Test func numbersInsideLineAreNotTimestamps() {
        let style = LogLineStyle.of("[collect] 신규 지표 12건 저장 at 09:19:02")
        #expect(style.timestamp.isEmpty)
        #expect(style.body == "[collect] 신규 지표 12건 저장 at 09:19:02")
    }
}
