// 설정 파일 값을 `plutil -p`와 같은 모양의 색 조각 목록으로 바꾸는 계산
import Foundation

/// 설정 카드의 글자 조각 종류. 키는 파랑, 문자열은 초록, 숫자(참거짓·날짜 포함)는 노랑, 나머지는 기본 색이다.
enum PlistRunKind: Equatable, Sendable {
    case plain, key, string, number
}

/// 같은 색으로 그리는 글자 한 조각.
struct PlistRun: Equatable, Sendable {
    var text: String
    var kind: PlistRunKind
}

/// `plutil -p` 모양 글자를 만든다. 키는 `plutil -p`처럼 대소문자를 가리지 않는 알파벳순(같으면 바이트순), 사전은 `"키" => 값`, 배열은 `0 => 값`, 들여쓰기는 두 칸이다.
enum PlistPrinter {
    static func runs(of plist: Any) -> [PlistRun] {
        var runs: [PlistRun] = []
        append(plist, indent: 0, to: &runs)
        return runs
    }

    /// 색을 빼고 글자만 이은 것(시험·복사용).
    static func text(of plist: Any) -> String {
        runs(of: plist).map(\.text).joined()
    }

    /// 대소문자를 가리지 않고 비교하고, 같으면 글자 값 순서로 정한다.
    private static func keyOrder(_ lhs: String, _ rhs: String) -> Bool {
        let result = lhs.compare(rhs, options: [.caseInsensitive, .literal])
        return result == .orderedSame ? lhs < rhs : result == .orderedAscending
    }

    private static func append(_ value: Any, indent: Int, to runs: inout [PlistRun]) {
        let pad = String(repeating: "  ", count: indent)
        let inner = pad + "  "
        if let dict = value as? [String: Any] {
            runs.append(PlistRun(text: "{\n", kind: .plain))
            for key in dict.keys.sorted(by: keyOrder) {
                runs.append(PlistRun(text: inner, kind: .plain))
                runs.append(PlistRun(text: "\"\(key)\"", kind: .key))
                runs.append(PlistRun(text: " => ", kind: .plain))
                append(dict[key] as Any, indent: indent + 1, to: &runs)
                runs.append(PlistRun(text: "\n", kind: .plain))
            }
            runs.append(PlistRun(text: pad + "}", kind: .plain))
        } else if let array = value as? [Any] {
            runs.append(PlistRun(text: "[\n", kind: .plain))
            for (index, item) in array.enumerated() {
                runs.append(PlistRun(text: inner, kind: .plain))
                runs.append(PlistRun(text: "\(index)", kind: .number))
                runs.append(PlistRun(text: " => ", kind: .plain))
                append(item, indent: indent + 1, to: &runs)
                runs.append(PlistRun(text: "\n", kind: .plain))
            }
            runs.append(PlistRun(text: pad + "]", kind: .plain))
        } else if let string = value as? String {
            runs.append(PlistRun(text: "\"\(string)\"", kind: .string))
        } else if let number = value as? NSNumber {
            runs.append(PlistRun(text: text(of: number), kind: .number))
        } else if let date = value as? Date {
            runs.append(PlistRun(text: text(of: date), kind: .number))
        } else if let data = value as? Data {
            let hex = data.map { String(format: "%02x", $0) }.joined()
            runs.append(PlistRun(text: "{length = \(data.count), bytes = 0x\(hex)}", kind: .plain))
        } else {
            runs.append(PlistRun(text: "\(value)", kind: .plain))
        }
    }

    private static func text(of number: NSNumber) -> String {
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "true" : "false" }
        if CFNumberIsFloatType(number) {
            let double = number.doubleValue
            if double == double.rounded(), abs(double) < 1e15 { return String(Int(double)) }
            return "\(double)"
        }
        return number.stringValue
    }

    private static func text(of date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss '+0000'"
        return formatter.string(from: date)
    }
}
