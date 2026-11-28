// 설정·로그 카드가 함께 쓰는 틀: 카드 바탕, 접는 머리, 어두운 고정폭 상자와 그 색
import SwiftUI

/// 상세 카드 색과 글꼴.
enum DetailStyle {
    static let monoSize: CGFloat = 10.5
    static var mono: Font { .system(size: monoSize, design: .monospaced) }

    /// 카드 바탕. 창 바탕이 흰색인 라이트에서는 반투명 흰색이 보이지 않아 옅은 회색으로 띄운다.
    static func cardFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.035)
    }

    /// 설정·로그 상자는 유리 없이 불투명한 어두운 바탕이다.
    static func terminalFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 24 / 255, green: 25 / 255, blue: 33 / 255)
            : Color(red: 73 / 255, green: 72 / 255, blue: 83 / 255)
    }

    static func terminalText(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0xCF / 255, green: 0xD9 / 255, blue: 1)
            : Color(red: 0xD9 / 255, green: 0xE2 / 255, blue: 1)
    }

    static func color(of kind: PlistRunKind, scheme: ColorScheme) -> Color {
        switch kind {
        case .plain: terminalText(scheme)
        case .key: Color(red: 0x9D / 255, green: 0xB4 / 255, blue: 1)
        case .string: Color(red: 0xA5 / 255, green: 0xE3 / 255, blue: 0xB0 / 255)
        case .number: Color(red: 1, green: 0xD1 / 255, blue: 0x80 / 255)
        }
    }

    /// 로그 줄 색. 보통 줄은 상자 기본 글자색이다.
    static func color(of kind: LogLineKind, scheme: ColorScheme) -> Color {
        switch kind {
        case .plain: terminalText(scheme)
        case .error: Color(red: 1, green: 0x8A / 255, blue: 0x80 / 255)
        case .warning: Color(red: 1, green: 0xD1 / 255, blue: 0x80 / 255)
        case .success: Color(red: 0x8B / 255, green: 0xE2 / 255, blue: 0x8B / 255)
        }
    }

    /// 로그 줄 앞 시각의 흐린 색.
    static let logTimestamp = Color(red: 0x8A / 255, green: 0x93 / 255, blue: 0xB8 / 255)
}

/// 카드 한 장: 접는 머리 한 줄과 펼쳤을 때 보이는 안쪽. 머리 줄 어디를 눌러도 접고 편다.
struct DetailCardShell<Header: View, Content: View>: View {
    @Binding var isOpen: Bool
    @ViewBuilder var header: () -> Header
    @ViewBuilder var content: () -> Content

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                header()
                DisclosureTriangle(isOpen: isOpen)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) { isOpen.toggle() }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isOpen ? "펼침" : "접힘")
            .accessibilityAction { isOpen.toggle() }
            if isOpen {
                content()
            }
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(DetailStyle.cardFill(colorScheme)))
    }
}

/// 카드 머리의 작은 제목(`설정`, `로그`).
struct DetailCardTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.3)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
    }
}

/// 어두운 바탕에 고정폭 글꼴로 그리는 상자. 넘치면 상자 안에서 스크롤한다.
/// - `maxHeight`가 있으면 내용 높이만큼 차지하되 그 값을 넘지 않는다. nil이면 남은 높이를 채운다.
struct TerminalBox<Content: View>: View {
    var maxHeight: CGFloat?
    var minHeight: CGFloat = 0
    @ViewBuilder var content: () -> Content

    @Environment(\.colorScheme) private var colorScheme
    @State private var contentHeight: CGFloat = .greatestFiniteMagnitude

    var body: some View {
        ScrollView {
            content()
                .padding(.vertical, 8)
                .padding(.horizontal, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
        }
        .scrollIndicators(.automatic)
        .frame(height: maxHeight.map { max(minHeight, min(contentHeight, $0)) })
        .frame(minHeight: minHeight, maxHeight: maxHeight == nil ? .infinity : nil)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(DetailStyle.terminalFill(colorScheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
