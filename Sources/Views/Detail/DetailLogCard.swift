// 상세 화면의 로그 카드: 머리에 `로그`와 로그 경로·크기, 안에 로그 끝부분(줄 종류별 색, 열면 맨 아래가 보인다)
import SwiftUI

struct DetailLogCard: View {
    let log: LogContent
    @Binding var isOpen: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        DetailCardShell(isOpen: $isOpen) {
            DetailCardTitle(text: "로그")
            MiddleTruncatedText(full: log.path, isMedium: true, alignment: .trailing)
            Text("· \(log.sizeText)")
                .font(.system(size: DetailStyle.monoSize, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        } content: {
            TerminalBox(minHeight: 70) {
                LogLines(lines: log.lines, scheme: colorScheme)
            }
        }
        .frame(minHeight: isOpen ? 120 : nil, maxHeight: isOpen ? .infinity : nil, alignment: .top)
    }
}

/// 로그 줄들. 줄 앞 시각은 흐리게, 나머지는 줄 종류 색으로 칠한다(`LogLineStyle`).
/// 처음 그릴 때와 줄이 바뀔 때 맨 아래(최신 줄)로 스크롤한다.
private struct LogLines: View {
    let lines: [String]
    let scheme: ColorScheme

    var body: some View {
        ScrollViewReader { proxy in
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(lines.indices, id: \.self) { index in
                    line(lines[index])
                        .font(DetailStyle.mono)
                        .padding(.vertical, 1.6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .textSelection(.enabled)
            .task(id: lines) {
                guard let last = lines.indices.last else { return }
                // 줄이 자리를 잡은 다음에 스크롤해야 맨 아래에 닿는다.
                try? await Task.sleep(for: .milliseconds(30))
                proxy.scrollTo(last, anchor: .bottom)
            }
        }
    }

    private func line(_ text: String) -> Text {
        guard !text.isEmpty else { return Text(" ") }
        let style = LogLineStyle.of(text)
        let timestamp = Text(style.timestamp).foregroundStyle(DetailStyle.logTimestamp)
        let body = Text(style.body).foregroundStyle(DetailStyle.color(of: style.kind, scheme: scheme))
        return Text("\(timestamp)\(body)")
    }
}
