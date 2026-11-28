// 가운데 줄임(앞 40%, 뒤 60%)의 단위 테스트. 글자 하나가 한 칸인 가짜 폭으로 시험한다
import Testing
@testable import Launchduck

struct MiddleTruncationTests {
    private let path = "/Users/example/Library/LaunchAgents/com.example.daily-metrics.plist"

    @Test func shortenedKeepsFortyPercentHeadAndSixtyPercentTail() {
        #expect(MiddleTruncation.shortened("abcdefghij", keep: 5) == "ab…hij")
        #expect(MiddleTruncation.shortened("abcdefghij", keep: 0) == "…")
    }

    @Test func fullTextIsKeptWhenItFits() {
        #expect(MiddleTruncation.fit(path) { $0.count <= path.count } == path)
    }

    @Test(arguments: [10, 20, 33, 50])
    func fitFindsLongestCandidateThatFits(width: Int) {
        let result = MiddleTruncation.fit(path) { $0.count <= width }
        #expect(result.count == width)
        #expect(result.contains("…"))
        #expect(result.hasSuffix("metrics.plist") || width < 24)
        #expect(result.hasPrefix(String(path.prefix(Int((Double(width - 1) * 0.4).rounded(.up))))))
    }

    @Test func tooNarrowGivesJustTheEllipsis() {
        #expect(MiddleTruncation.fit(path) { $0.count <= 0 } == "…")
    }
}
