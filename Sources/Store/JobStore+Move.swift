// 작업 저장소의 탭 이동: 내 작업과 그 외 사이로 작업을 옮긴다(우클릭 메뉴·메뉴바 작업 메뉴가 쓴다)
import Foundation

extension JobStore {
    static let movedMessage = "이동 완료"
    static let removeFromMineTitle = "내 작업에서 빼기"
    static let moveToMineTitle = "내 작업으로 옮기기"

    /// 우클릭·메뉴바 항목 문구. 내 작업이면 `내 작업에서 빼기`, 그 외면 `내 작업으로 옮기기`.
    static func moveTitle(for tab: JobTab) -> String {
        switch tab {
        case .mine: removeFromMineTitle
        case .others: moveToMineTitle
        }
    }

    /// 작업을 반대편 탭으로 옮긴다. `jobs.json`의 `tab` 칸을 고치고 알림 `이동 완료`를 띄운다.
    ///
    /// 내 작업으로 옮길 때 프로젝트가 비어 있으면 출처 앱 이름에서 `.app`을 뗀 이름(20자 제한)으로 채운다.
    /// 설명은 채우지 않고, 이미 있는 프로젝트는 덮어쓰지 않으며, 출처 앱 이름이 없으면 비워 둔다.
    ///
    /// 보고 있던 작업이 그 탭에서 빠지면 `rebuild()`가 화면 순서상 다음(없으면 이전) 작업을 고른다.
    /// 다른 작업을 옮기면 선택은 그대로다. `jobs.json`이 읽기 전용이면 `updateAppData`가 막고 깨짐 알림을 띄운다.
    /// 옮겼으면 true. 없는 Label이면 아무것도 하지 않는다.
    @discardableResult
    func moveToOtherTab(_ label: String) async -> Bool {
        guard let job = jobs.first(where: { $0.label == label }) else { return false }
        let target: JobTab = job.tab == .mine ? .others : .mine
        let origin = target == .mine ? job.originAppName.map { String($0.dropLast(".app".count)) } : nil
        return await updateAppData(.tab(target), for: label, toast: Self.movedMessage, fillingProject: origin)
    }
}
