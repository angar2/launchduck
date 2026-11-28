// launchctl list·print·print-disabled 출력 글자에서 필요한 칸만 느슨하게 읽는 순수 함수 모음
import Foundation

/// `launchctl list` 한 줄: 올라가 있는 작업의 PID와 마지막 종료 상태.
struct ListEntry: Equatable, Sendable {
    var pid: Int?
    var lastExitStatus: Int?
}

/// `launchctl print gui/<uid>/<Label>`에서 읽는 네 칸. 못 찾은 칸은 nil이다.
struct ServiceDetail: Equatable, Sendable {
    var state: String?
    var pid: Int?
    var runs: Int?
    var lastExitCode: Int?
}

/// 애플은 `launchctl` 출력 형식을 보장하지 않으므로 칸을 못 찾아도 멈추지 않고 비운다.
enum LaunchctlParsers {
    /// `launchctl list` 결과. 첫 줄 머리(`PID\tStatus\tLabel`)와 읽을 수 없는 줄은 건너뛴다.
    static func parseList(_ text: String) -> [String: ListEntry] {
        var result: [String: ListEntry] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let columns = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard columns.count == 3 else { continue }
            let pidText = columns[0].trimmingCharacters(in: .whitespaces)
            let statusText = columns[1].trimmingCharacters(in: .whitespaces)
            let label = columns[2].trimmingCharacters(in: .whitespaces)
            if label.isEmpty || label == "Label" { continue }
            result[label] = ListEntry(pid: Int(pidText), lastExitStatus: Int(statusText))
        }
        return result
    }

    /// `launchctl print` 결과에서 `state`·`pid`·`runs`·`last exit code` 네 칸을 읽는다.
    /// 맨 위 단계(머리 줄 바로 안쪽)의 `키 = 값` 줄만 본다. 안쪽 블록에 같은 이름이 있어도 무시한다.
    static func parsePrint(_ text: String) -> ServiceDetail {
        let fields = topLevelFields(text)
        let exitText = fields["last exit code"] ?? fields["last exit status"]
        return ServiceDetail(
            state: fields["state"],
            pid: fields["pid"].flatMap { Int($0) },
            runs: fields["runs"].flatMap { Int($0) },
            // "(never exited)"처럼 숫자가 아니면 값 없음이다.
            lastExitCode: exitText.flatMap { Int($0) })
    }

    /// `launchctl print-disabled gui/<uid>` 결과: Label → 꺼짐 여부(true = 꺼짐).
    /// 줄 모양은 `"Label" => disabled|enabled`이고, 옛 형식의 `true|false`도 읽는다.
    static func parsePrintDisabled(_ text: String) -> [String: Bool] {
        var result: [String: Bool] = [:]
        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("\""), let arrow = line.range(of: "=>") else { continue }
            let labelPart = line[line.startIndex..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
            guard labelPart.count >= 2, labelPart.hasSuffix("\"") else { continue }
            let label = String(labelPart.dropFirst().dropLast())
            let value = line[arrow.upperBound...].trimmingCharacters(in: .whitespaces).lowercased()
            switch value {
            case "disabled", "true": result[label] = true
            case "enabled", "false": result[label] = false
            default: continue
            }
        }
        return result
    }

    // MARK: 내부

    /// 머리 줄 아래 가장 바깥 단계(들여쓰기가 가장 얕은 줄들)의 `키 = 값`을 모은다. 같은 키는 처음 것만 쓴다.
    private static func topLevelFields(_ text: String) -> [String: String] {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        // 머리 줄(`gui/501/label = {`)은 안쪽 칸이 아니다.
        if let first = lines.first, first.trimmingCharacters(in: .whitespaces).hasSuffix("{"),
           indent(of: first) == 0 {
            lines.removeFirst()
        }
        // 끝의 닫는 괄호(`}`)는 `키 = 값` 줄이 아니므로 기준에서 뺀다.
        let fieldLines = lines.filter { $0.contains(" = ") }
        guard let base = fieldLines.map(indent(of:)).min() else { return [:] }
        var fields: [String: String] = [:]
        for line in fieldLines where indent(of: line) == base {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let separator = trimmed.range(of: " = ") else { continue }
            let key = String(trimmed[trimmed.startIndex..<separator.lowerBound])
            let value = String(trimmed[separator.upperBound...]).trimmingCharacters(in: .whitespaces)
            if fields[key] == nil { fields[key] = value }
        }
        return fields
    }

    private static func indent(of line: String) -> Int {
        line.prefix(while: { $0 == " " || $0 == "\t" }).count
    }
}
