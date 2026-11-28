// 화면 아래 가운데에 잠깐 떴다 사라지는 유리 알약 알림
import SwiftUI

struct ToastOverlay: View {
    let toast: JobStore.Toast?

    var body: some View {
        ZStack {
            if let toast {
                Text(toast.text)
                    .font(.system(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: Capsule())
                    .id(toast.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 26)
        .padding(.horizontal, 16)
        .animation(.easeOut(duration: 0.28), value: toast)
        .allowsHitTesting(false)
    }
}
