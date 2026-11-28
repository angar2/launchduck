// 설정 파일 값을 `plutil -p` 모양 글자로 바꾸는 계산의 단위 테스트(기대 글자는 실제 `plutil -p` 출력에서 옮겼다)
import Foundation
import Testing
@testable import Launchduck

struct PlistPrinterTests {
    private let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
    <key>Label</key><string>a "q" \\b</string>
    <key>RunAtLoad</key><true/><key>KeepAlive</key><false/>
    <key>Real</key><real>1.5</real><key>Int</key><integer>3</integer>
    <key>Empty</key><dict/><key>EmptyA</key><array/>
    <key>D</key><date>2026-01-01T00:00:00Z</date><key>Dat</key><data>AAEC</data>
    <key>Nested</key><array><dict><key>Hour</key><integer>3</integer></dict><string>x</string></array>
    <key>KeepAliveD</key><dict><key>SuccessfulExit</key><false/></dict>
    <key>nl</key><string>line1
    line2</string>
    </dict></plist>
    """

    private func parse() throws -> Any {
        try PropertyListSerialization.propertyList(from: Data(xml.utf8), options: [], format: nil)
    }

    @Test func matchesPlutilOutput() throws {
        let expected = """
        {
          "D" => 2026-01-01 00:00:00 +0000
          "Dat" => {length = 3, bytes = 0x000102}
          "Empty" => {
          }
          "EmptyA" => [
          ]
          "Int" => 3
          "KeepAlive" => false
          "KeepAliveD" => {
            "SuccessfulExit" => false
          }
          "Label" => "a "q" \\b"
          "Nested" => [
            0 => {
              "Hour" => 3
            }
            1 => "x"
          ]
          "nl" => "line1
        line2"
          "Real" => 1.5
          "RunAtLoad" => true
        }
        """
        #expect(PlistPrinter.text(of: try parse()) == expected)
    }

    @Test func emptyTopLevelDictionary() {
        #expect(PlistPrinter.text(of: [String: Any]()) == "{\n}")
    }

    @Test func colorsKeysStringsAndNumbers() throws {
        let runs = PlistPrinter.runs(of: ["Label": "x", "Hour": 3, "On": true, "Args": ["a"]] as [String: Any])
        func kinds(_ text: String) -> [PlistRunKind] { runs.filter { $0.text == text }.map(\.kind) }
        #expect(kinds("\"Label\"") == [.key])
        #expect(kinds("\"x\"") == [.string])
        #expect(kinds("3") == [.number])
        #expect(kinds("true") == [.number])
        #expect(kinds("0") == [.number])
        #expect(kinds("\"a\"") == [.string])
    }

    @Test func keysAreSortedIgnoringCaseThenByCharacterValue() {
        let text = PlistPrinter.text(of: ["b": 1, "B": 2, "a": 3, "C": 4] as [String: Any])
        #expect(text == "{\n  \"a\" => 3\n  \"B\" => 2\n  \"b\" => 1\n  \"C\" => 4\n}")
    }
}
