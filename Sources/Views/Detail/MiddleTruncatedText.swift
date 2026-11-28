// 자리 폭에 맞춰 가운데를 …으로 줄여 보여 주는 한 줄 고정폭 글자(앞 40%, 뒤 60%). 창 크기가 바뀌면 다시 맞춘다
import AppKit
import SwiftUI

struct MiddleTruncatedText: View {
    let full: String
    var isMedium = false
    var alignment: Alignment = .leading

    @State private var width: CGFloat?

    var body: some View {
        Text(shown)
            .font(.system(size: DetailStyle.monoSize, weight: isMedium ? .medium : .regular, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: alignment)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            .help(full)
    }

    /// 아직 폭을 모르면 전체 글자다. 안다면 들어가는 가장 긴 줄임 글자다.
    private var shown: String {
        guard let width else { return full }
        let font = NSFont.monospacedSystemFont(ofSize: DetailStyle.monoSize, weight: isMedium ? .medium : .regular)
        return MiddleTruncation.fit(full) { candidate in
            (candidate as NSString).size(withAttributes: [.font: font]).width <= width - 1
        }
    }
}
