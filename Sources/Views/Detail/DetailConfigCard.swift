// 상세 화면의 설정 카드: 머리에 `설정`과 설정 파일 경로, 안에 `plutil -p` 모양의 색칠한 설정 내용
import SwiftUI

struct DetailConfigCard: View {
    let path: String
    let runs: [PlistRun]
    @Binding var isOpen: Bool
    /// 로그 카드가 없거나 접혀 있으면 설정 카드가 남은 높이를 채운다.
    let fillsHeight: Bool

    /// 로그 카드와 함께 있을 때 설정 상자의 최대 높이(84px).
    private static let sharedMaxHeight: CGFloat = 84

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        DetailCardShell(isOpen: $isOpen) {
            DetailCardTitle(text: "설정")
            MiddleTruncatedText(full: path)
        } content: {
            TerminalBox(maxHeight: fillsHeight ? nil : Self.sharedMaxHeight) {
                Text(coloredText)
                    .font(DetailStyle.mono)
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxHeight: isOpen && fillsHeight ? .infinity : nil, alignment: .top)
    }

    /// 키는 파랑, 문자열은 초록, 숫자는 노랑으로 칠한다.
    private var coloredText: AttributedString {
        var result = AttributedString()
        for run in runs {
            var piece = AttributedString(run.text)
            piece.foregroundColor = DetailStyle.color(of: run.kind, scheme: colorScheme)
            result.append(piece)
        }
        return result
    }
}
