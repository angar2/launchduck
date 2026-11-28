import CoreGraphics

/// 앱 전체에서 함께 쓰는 고정값.
enum AppInfo {
    /// 기본 창 크기. 733x453이다.
    static let defaultWindowSize = CGSize(width: 733, height: 453)
    /// 왼쪽 목록의 처음 폭. 가장자리를 끌어 바꿀 수 있다.
    static let sidebarWidth: CGFloat = 270
    /// 왼쪽 목록의 최소 폭. 이보다 좁게 끌 수 없다.
    static let sidebarMinWidth: CGFloat = 220
    /// 왼쪽 목록의 최대 폭이 창 가로 폭에서 차지하는 비율.
    static let sidebarMaxWidthRatio: CGFloat = 0.5
    /// 창 위쪽 제목 줄과 도구 모음이 차지하는 높이. 창 크기에서 화면 내용 크기를 구할 때 뺀다(실측 52).
    static let windowChromeHeight: CGFloat = 52
    /// 창 최소 크기(창 전체 기준). 가로 600이면 최소 폭 사이드(220)에 상세가 380 남고 사이드도 창 폭의 50% 안에 든다.
    /// 세로 420이면 설정·로그 카드가 눌려 모양이 바뀌지 않고 상세가 한 화면에 들어간다(개발자 실측).
    static let windowMinSize = CGSize(width: 600, height: 420)

    /// 창 가로 폭에서 허용되는 왼쪽 목록 최대 폭. 최소 폭보다 작아지지 않는다.
    static func sidebarMaxWidth(windowWidth: CGFloat) -> CGFloat {
        max(sidebarMinWidth, windowWidth * sidebarMaxWidthRatio)
    }

    /// 왼쪽 목록 폭을 최소 폭과 창 폭 기준 최대 폭 사이로 맞춘다.
    static func clampedSidebarWidth(_ width: CGFloat, windowWidth: CGFloat) -> CGFloat {
        min(max(width, sidebarMinWidth), sidebarMaxWidth(windowWidth: windowWidth))
    }
}
