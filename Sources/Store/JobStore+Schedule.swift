// 일정 수정 저장: 설정 파일의 일정 키를 고쳐 쓰고, 켜진 작업은 다시 올리고, 알림을 띄우고, 다시 읽는다
import Foundation

extension JobStore {
    /// 일정 수정 단추를 내는가: 내 작업 탭이고, 고칠 수 있는 일정이며, 설정 파일이 바로 가기가 아니다.
    /// 월·일 지정, 매시 N분, 파일 감시 등 고칠 수 없는 일정은 글자만 보여 준다.
    func canEditSchedule(_ job: Job) -> Bool {
        job.tab == .mine && job.schedule.isEditable && !job.definition.isSymbolicLink
    }

    /// 일정 수정 단추를 막는가: 실행 중이거나(다시 올리면 도는 프로세스가 죽는다) 같은 작업에 명령이 나가 있다.
    func isScheduleEditBlocked(_ job: Job) -> Bool {
        if case .running = job.status { return true }
        return isControlPending(job.label)
    }

    /// 수정 창의 입력을 저장한다. 설정 파일을 고치고, 켜져 있던 작업만 다시 올린다.
    ///
    /// 설정 파일이 바뀌었으면 true(창을 닫는다). 요일 없음·쓰기 실패처럼 아무것도 바뀌지 않았으면 false(창을 열어 둔다).
    /// 파일은 바뀌었는데 다시 올리기가 실패한 경우도 true이며, 알림에 `launchctl`의 오류 문장을 그대로 보여 준다.
    @discardableResult
    func saveSchedule(_ draft: ScheduleDraft, label: String) async -> Bool {
        guard let job = jobs.first(where: { $0.label == label }),
              canEditSchedule(job), !isScheduleEditBlocked(job) else { return false }
        guard let edit = draft.edit else {
            showToast(ToastMessage.pickWeekdays)
            return false
        }
        let wasOn = job.status != .off
        let fileURL = job.definition.fileURL
        controlPendingLabels.insert(label)
        defer { controlPendingLabels.remove(label) }

        do {
            try await Self.write(edit, to: fileURL, label: label, backupsDirectory: paths.backupsDirectory)
        } catch {
            showToast((error as? ScheduleWriteError)?.toastText ?? "\(error)")
            return false
        }
        if wasOn {
            do {
                try await controller.reload(label: label, fileURL: fileURL)
                showToast(ToastMessage.saved)
            } catch let error as LaunchctlError {
                showToast(error.toastText)
            } catch {
                showToast("\(error)")
            }
        } else {
            showToast(ToastMessage.saved)
        }
        // 고친 파일과 올라간 상태를 함께 다시 읽어 일정 글자와 상태를 한 번에 맞춘다.
        await reload()
        return true
    }

    @concurrent
    private static func write(_ edit: ScheduleEdit, to fileURL: URL, label: String, backupsDirectory: URL) async throws {
        try ScheduleWriter(backupsDirectory: backupsDirectory).apply(edit, to: fileURL, label: label)
    }
}
