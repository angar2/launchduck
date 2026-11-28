// 설정 파일·launchd 상태·앱 데이터를 Label로 합친 작업 하나(화면이 보는 값)
import Foundation

/// 작업 저장소의 작업 하나. 설정은 파일에서, 상태는 `launchctl`에서, 설명·프로젝트·탭은 `jobs.json`에서 온다.
struct Job: Identifiable, Equatable, Sendable {
    var definition: JobDefinition
    /// `jobs.json`의 항목. 기록이 없으면 nil.
    var appData: AppDataEntry?
    /// 꺼짐 목록에 꺼짐으로 있는가.
    var isDisabled: Bool
    var runtime: JobRuntime
    /// `print`로 자세히 읽은 값(로그인 시 작업과 선택한 작업만).
    var detail: ServiceDetail?

    var id: String { definition.label }
    var label: String { definition.label }
    var schedule: JobSchedule { definition.schedule }

    /// 기록이 없거나 알 수 없는 값이면 그 외.
    var tab: JobTab { appData?.tab ?? .others }
    /// 프로젝트 이름. nil이면 미분류.
    var project: String? { appData?.project }
    var description: String? { appData?.description }

    var status: JobStatus { JobStatus.judge(isDisabled: isDisabled, runtime: runtime, schedule: schedule) }

    /// 목록 카드 오른쪽 작은 일정 글자. 정해진 시각·일정 간격 작업에만 붙는다.
    var cardScheduleText: String? {
        switch schedule.kind {
        case .fixedTime, .interval: schedule.text
        default: nil
        }
    }

    /// 출처 앱 이름(예: `VendorA.app`). 그 외 탭에서 설명 자리에 보인다.
    var originAppName: String? { Self.originAppName(programPath: definition.programArguments.first) }

    /// 목록 카드 아래 글자: 내 작업은 설명, 그 외는 출처 앱 이름.
    var cardSubtitle: String? {
        switch tab {
        case .mine: description
        case .others: originAppName
        }
    }

    /// 실행 파일 경로 안 가장 바깥쪽 `.app` 묶음 이름. 앱 안 도우미 앱보다 그 앱을 깐 바깥 앱이 출처다.
    static func originAppName(programPath: String?) -> String? {
        guard let programPath else { return nil }
        return programPath.split(separator: "/")
            .first { $0.count > 4 && $0.hasSuffix(".app") }
            .map(String.init)
    }
}
