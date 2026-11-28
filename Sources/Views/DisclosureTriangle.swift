// 폴더 머리·설정 카드·로그 카드의 접힘 표시: 아래를 향한 채운 작은 삼각형, 접히면 왼쪽으로 돈다
import SwiftUI

struct DisclosureTriangle: View {
    let isOpen: Bool

    var body: some View {
        Triangle()
            .fill(.secondary)
            .frame(width: 8, height: 4)
            .frame(width: 9, height: 9)
            .rotationEffect(.degrees(isOpen ? 0 : -90))
            .accessibilityHidden(true)
    }

    private struct Triangle: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}
