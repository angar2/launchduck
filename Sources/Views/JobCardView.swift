// 목록 카드 한 장: 상태 점, Label, 작은 일정 글자, 아래 설명(그 외 탭은 출처 앱 이름)
import SwiftUI

struct JobCardView: View {
    let job: Job
    let isSelected: Bool
    let select: () -> Void
    /// 우클릭 메뉴(또는 접근성 동작)에서 탭을 옮길 때.
    let move: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    /// 우클릭 메뉴가 열려 있는 동안 true. 카드를 메뉴가 닫힐 때까지 강조한다.
    @State private var isMenuOpen = false

    private var moveTitle: String { JobStore.moveTitle(for: job.tab) }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            StatusDot(status: job.status)
                .padding(.top, 4.5)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(job.label)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let schedule = job.cardScheduleText {
                        Text(schedule)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                // 이름 줄 높이(12pt x 1.45)에 맞춘다.
                .frame(minHeight: 17)
                if let subtitle = job.cardSubtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.top, 1)
                }
            }
        }
        // 여백 5에 투명 테두리 1이 더해진다.
        .padding(.vertical, 6)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background)
        .background {
            JobCardContextMenu(title: moveTitle, onOpenChange: { isMenuOpen = $0 }, perform: move)
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture(perform: select)
        .onHover { isHovered = $0 }
        .help(job.label)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select() }
        .accessibilityAction(named: moveTitle, move)
    }

    /// 선택한 카드는 밝은 바탕에 테두리와 그림자로 띄운다. 마우스를 올리거나 우클릭 메뉴가 열려 있으면 옅은 바탕.
    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if isSelected {
            shape
                .fill(colorScheme == .dark
                      ? Color(red: 60 / 255, green: 66 / 255, blue: 96 / 255).opacity(0.62)
                      : Color.white.opacity(0.70))
                .overlay(shape.strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.06), lineWidth: 1))
                .shadow(color: Color(red: 30 / 255, green: 40 / 255, blue: 100 / 255).opacity(0.14), radius: 7, y: 4)
        } else if isHovered || isMenuOpen {
            shape.fill(colorScheme == .dark ? Color.white.opacity(0.13) : Color.white.opacity(0.72))
        }
    }
}
