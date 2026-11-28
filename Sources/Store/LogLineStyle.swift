// 로그 한 줄의 색 종류(오류·경고·완료·보통)와 줄 앞 시각을 글자에서 판정하는 계산
import Foundation

/// 로그 줄 색 종류. 오류는 빨강, 경고는 노랑, 완료는 초록, 보통은 기본 색이다.
enum LogLineKind: Equatable, Sendable {
    case plain, error, warning, success
}

/// 로그 한 줄을 나눈 결과. 줄 앞 시각은 흐리게, 나머지는 `kind` 색으로 그린다.
struct LogLineStyle: Equatable, Sendable {
    /// 줄 맨 앞의 시각 글자(뒤 공백 포함). 없으면 빈 글자.
    var timestamp: String
    /// 시각을 뺀 나머지 글자.
    var body: String
    var kind: LogLineKind

    /// 실제 로그에는 줄 종류 정보가 없어서 흔한 낱말로 고른다. 오류 > 경고 > 완료 순으로 먼저 맞는 것을 쓴다.
    /// - 오류: error·fatal·fail·exception·traceback·panic·critical(…Error 같은 이름 포함), `오류`·`에러`·`실패`, 0이 아닌 종료 코드
    /// - 경고: warn·warning·deprecated, `경고`
    /// - 완료: done·success·succeeded·completed·finished, `완료`·`성공`·`종료`
    /// - 줄 앞 시각: `2026-11-25 09:19:02`, `2026-11-25T09:19:05+09:00`, `09:19:02` 꼴(대괄호로 감싸도 된다)
    static func of(_ line: String) -> LogLineStyle {
        let ns = line as NSString
        var split = 0
        if let match = Pattern.timestamp.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
            split = match.range.length
        }
        let timestamp = ns.substring(to: split)
        let body = ns.substring(from: split)
        return LogLineStyle(timestamp: timestamp, body: body, kind: kind(of: body))
    }

    private static func kind(of body: String) -> LogLineKind {
        let range = NSRange(location: 0, length: (body as NSString).length)
        func has(_ pattern: NSRegularExpression) -> Bool { pattern.firstMatch(in: body, range: range) != nil }
        if has(Pattern.error) { return .error }
        if has(Pattern.warning) { return .warning }
        if has(Pattern.success) { return .success }
        return .plain
    }

    private enum Pattern {
        static let timestamp = make(#"^\[?(?:\d{4}-\d{2}-\d{2}[ T])?\d{2}:\d{2}:\d{2}(?:[.,]\d+)?(?:Z|[+-]\d{2}:?\d{2})?\]?\s*"#)
        static let error = make(#"\b(?:error|errors|exception|err|fatal|fail|fails|failed|failure|traceback|panic|critical)\b|(?-i:[A-Z]\w*(?:Error|Exception))\b|오류|에러|실패|(?:exit code|exit status|종료 코드)\s*[1-9]"#)
        static let warning = make(#"\b(?:warn|warning|warnings|deprecated)\b|경고"#)
        static let success = make(#"\b(?:done|success|succeeded|successful|successfully|completed|finished)\b|완료|성공|종료"#)

        private static func make(_ pattern: String) -> NSRegularExpression {
            // 고정된 패턴이라 실패하지 않는다.
            try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        }
    }
}
