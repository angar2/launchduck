// 작업 조작(켜기·끄기·지금 실행·다시 시작): 명령을 내리고, 알림을 띄우고, 상태를 바로 다시 읽는다
import Foundation

extension JobStore {
    /// 조작 종류. 성공하면 알림 문구가 정해져 있다(`ToastMessage`).
    enum ControlAction: Equatable {
        case turnOn, turnOff, runNow, restart

        var successText: String {
            switch self {
            case .turnOn: ToastMessage.turnedOn
            case .turnOff: ToastMessage.turnedOff
            case .runNow: ToastMessage.started
            case .restart: ToastMessage.restarted
            }
        }
    }

    /// 조작은 내 작업 탭 작업에만 허용한다. 그 외 탭은 보기만 한다.
    func canControl(_ job: Job) -> Bool { job.tab == .mine }

    /// 그 작업에 명령이 나가 있는 중인가.
    func isControlPending(_ label: String) -> Bool { controlPendingLabels.contains(label) }

    /// 스위치: 켜면 `enable` → `bootstrap`, 끄면 `disable` → `bootout`. 이미 그 상태면 아무것도 하지 않는다.
    func setEnabled(_ enabled: Bool, label: String) async {
        await perform(enabled ? .turnOn : .turnOff, label: label)
    }

    /// 지금 실행: `kickstart`.
    func runNow(label: String) async {
        await perform(.runNow, label: label)
    }

    /// 다시 시작: `kickstart -k`. 확인 창은 화면이 먼저 띄운다.
    func restart(label: String) async {
        await perform(.restart, label: label)
    }

    private func perform(_ action: ControlAction, label: String) async {
        guard let job = jobs.first(where: { $0.label == label }), canControl(job), !isControlPending(label) else { return }
        if action == .turnOn, job.status != .off { return }
        if action == .turnOff, job.status == .off { return }
        controlPendingLabels.insert(label)
        do {
            switch action {
            case .turnOn: try await controller.turnOn(label: label, fileURL: job.definition.fileURL)
            case .turnOff: try await controller.turnOff(label: label)
            case .runNow: try await controller.runNow(label: label)
            case .restart: try await controller.restart(label: label)
            }
            showToast(action.successText)
        } catch let error as LaunchctlError {
            showToast(error.toastText)
        } catch {
            showToast("\(error)")
        }
        // 성공이든 실패든 실제 상태를 바로 다시 읽어 화면을 맞춘다.
        await refreshStatus()
        controlPendingLabels.remove(label)
    }
}
