// 작업 상태를 색 점으로 그리는 작은 그림(대기 중 파랑, 실행 중 초록, 완료됨 회색, 실패 빨강, 꺼짐 테두리만)
import SwiftUI

struct StatusDot: View {
    let status: JobStatus
    var size: CGFloat = 7

    var body: some View {
        Group {
            switch status {
            case .off:
                Circle().strokeBorder(Color.gray, lineWidth: 1.5)
            case .running:
                ringed(.green)
            case .failed:
                ringed(.red)
            case .completed:
                Circle().fill(Color.gray)
            case .waiting:
                Circle().fill(Color.blue)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(status.text)
    }

    /// 실행 중·실패는 점 둘레에 옅은 테를 두른다.
    private func ringed(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .background(Circle().fill(color.opacity(0.22)).padding(-2))
    }
}
