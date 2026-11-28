// 자동 업데이트 창구: Sparkle 업데이터를 보유하고 앱 메뉴 "업데이트 확인…"이 쓰는 서비스
import Foundation
import OSLog
import Observation
import Sparkle

/// 자동 업데이트 창구. Sparkle 업데이터 하나를 보유하고, 메뉴가 이 창구만 쓴다.
/// 앱을 켜 둔 동안 하루에 한 번 저절로 확인하고(Info.plist `SUEnableAutomaticChecks`·`SUScheduledCheckInterval`),
/// 메뉴 "업데이트 확인…"으로 지금 확인한다. 새 버전 알림·내려받기·설치·재실행 창은 Sparkle 표준 창이 맡는다.
@MainActor
@Observable
final class UpdateService {
    /// 지금 확인을 시작할 수 있는지. 확인이나 설치가 진행 중이면 false라 메뉴 항목이 막힌다.
    private(set) var canCheckForUpdates = false

    @ObservationIgnored private let controller: SPUStandardUpdaterController
    @ObservationIgnored private let eventDelegate = UpdateEventDelegate()
    @ObservationIgnored private var observation: NSKeyValueObservation?

    init() {
        // startingUpdater: true - 만들자마자 업데이터를 시작해 자동 확인 주기가 돈다.
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: eventDelegate,
            userDriverDelegate: nil
        )
        canCheckForUpdates = controller.updater.canCheckForUpdates
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            Task { @MainActor in self?.canCheckForUpdates = value }
        }
    }

    /// 메뉴 "업데이트 확인…". 새 버전이 있으면 표준 창이 뜨고, 없으면 "최신 버전" 안내가 뜬다.
    func checkForUpdates() {
        Logger.update.info("메뉴에서 업데이트 확인 시작")
        controller.checkForUpdates(nil)
    }
}

/// 확인 결과를 로그로 남기는 중계. 시험과 문제 추적에 쓴다.
private final class UpdateEventDelegate: NSObject, SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        Logger.update.info("새 버전 발견: \(item.displayVersionString, privacy: .public) (빌드 \(item.versionString, privacy: .public))")
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        Logger.update.info("최신 버전")
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        if let error {
            Logger.update.error("업데이트 확인 실패: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension Logger {
    /// 업데이트 로그. `log show --predicate 'subsystem == "com.angar2.launchduck"'`로 본다.
    static let update = Logger(subsystem: "com.angar2.launchduck", category: "update")
}
